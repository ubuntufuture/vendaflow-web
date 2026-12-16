import {BadRequestException,Controller,HttpCode,Inject,Post,Req,ServiceUnavailableException,UnauthorizedException} from '@nestjs/common';
import {createHash} from 'node:crypto';
import {AuthService,Public,type ApiRequest} from '../auth.js';
import {verifyMercadoPagoWebhook} from '../integrations/webhook-signatures.js';

@Controller()
export class BillingWebhookController {
 constructor(@Inject(AuthService) private readonly auth:AuthService){}
 @Public() @Post('/v1/webhooks/mercado-pago') @HttpCode(202)
 async receive(@Req() req:ApiRequest){
  const secret=this.auth.config.mercadoPagoWebhookSecret;
  if(!secret)throw new ServiceUnavailableException();
  // Read the exact query key; repeated/nested IDs are rejected by the validator.
  const query=new URLSearchParams(req.originalUrl.split('?')[1]??'');
  if(query.getAll('data.id').length!==1)throw new BadRequestException();
  const verified=verifyMercadoPagoWebhook({dataId:query.get('data.id'),requestId:req.headers['x-request-id'],signature:req.headers['x-signature']},secret);
  if(!verified)throw new UnauthorizedException();
  const body:unknown=req.body;
  if(!body||typeof body!=='object'||Array.isArray(body))throw new BadRequestException();
  const envelope=body as Record<string,unknown>;
  if(typeof envelope.type!=='string'||!['subscription_preapproval','subscription_authorized_payment','payment'].includes(envelope.type))throw new BadRequestException();
  if(!envelope.data||typeof envelope.data!=='object'||Array.isArray(envelope.data))throw new BadRequestException();
  const bodyId=(envelope.data as Record<string,unknown>).id;
  if(!['string','number'].includes(typeof bodyId)||(typeof bodyId==='number'&&!Number.isSafeInteger(bodyId))||String(bodyId).toLowerCase()!==verified.resourceId)throw new BadRequestException();
  const key=createHash('sha256').update(JSON.stringify([verified.resourceId,req.headers['x-request-id'],verified.timestamp])).digest('hex');
  // Do not persist the body, signature, cookies, tokens or caller-supplied tenant.
  // A failed commit must produce a retryable error, never an acknowledgement.
  try { await this.auth.db.tx({},client=>client.query('SELECT venda.accept_billing_webhook($1,$2,$3,$4,$5)',[this.auth.config.billingEnvironment,key,verified.resourceId,envelope.type,req.requestId])); } catch { throw new ServiceUnavailableException(); }
  return{accepted:true};
 }
}

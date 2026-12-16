export function webhookContract() {
 const header = name => ({name,in:'header',required:true,schema:{type:'string',maxLength:256}});
 const response = {description:'Persistido antes de responder; não comprova pagamento.',content:{'application/json':{schema:{type:'object',required:['accepted'],properties:{accepted:{type:'boolean',enum:[true]}}}}}};
 return {post:{
  operationId:'receiveMercadoPagoWebhook',summary:'Receber notificação assinada',security:[],
  parameters:[{name:'data.id',in:'query',required:true,schema:{type:'string',pattern:'^[A-Za-z0-9_-]{1,128}$'}},header('x-signature'),header('x-request-id')],
  requestBody:{required:true,content:{'application/json':{schema:{type:'object',description:'Envelope do provedor. Conteúdo não comprova pagamento.'}}}},
  responses:{202:response,400:{description:'Envelope inválido'},401:{description:'Assinatura inválida ou expirada'},503:{description:'Configuração ou armazenamento indisponível'}}
 }};
}

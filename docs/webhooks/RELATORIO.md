# Venda Flow AI — recebimento de notificações Mercado Pago

16/12/2026. Branch `codex/mercado-pago-webhook-inbox`. Repositório encontrado em `D:\VendaFlowAi`, sem alterações pendentes antes desta etapa.

## 1. Implementação efetiva

Novo `POST /v1/webhooks/mercado-pago`. Verifica HMAC oficial, identificador assinado na query, request ID e janela de cinco minutos. O identificador do corpo deve corresponder ao assinado. Tipos suportados: `subscription_preapproval`, `subscription_authorized_payment` e `payment`. O tipo é uma indicação não assinada de roteamento, nunca comprovação financeira.

A notificação é persistida em transação antes do HTTP 202. Reenvios concorrentes da mesma assinatura são deduplicados por ambiente, recurso, request ID e timestamp normalizado. O corpo, assinatura, tokens, cookies e organização enviados pelo chamador não são armazenados. A resposta não revela organização, assinatura ou existência do recurso.

Para assinatura já conhecida, agenda reconciliação pelo worker existente, que consulta o provedor e confere identidade/preço. Recursos desconhecidos ficam em `pending_lookup`; eventos financeiros ficam em `pending_payment_verification`. Esses estados são pendências explícitas, sem consumidor financeiro nesta entrega. Uma criação cujo provider ID ainda não foi gravado permanece protegida pelo reconciliador periódico existente; a inbox ainda não tem recuperação administrativa completa.

A migração 014 foi aplicada no PostgreSQL local persistente: três planos TESTE preservados, zero assinaturas e zero eventos externos. Smoke HTTP real: `/ready` 200 e webhook sem segredo 503; evidências em `evidencias/runtime.json` e `evidencias/http-local.json`. Nenhuma notificação altera assinatura, receita ou acesso pago a partir do corpo recebido. HTTPS e segredo oficial continuam necessários para entrega real. Sem segredo, o endpoint responde 503. Não foi criado um segredo fictício no runtime nem exposto túnel público.

## 2. Arquivos

- `venda-api/src/billing/webhook.controller.ts`: validação e ingestão.
- `venda-api/src/app.ts`, `config.ts`, `.env.example`: composição e configuração privada opcional.
- `venda-api/migrations/014_billing_webhook_inbox.up.sql`: inbox, deduplicação, privilégios e função de ingestão.
- `venda-api/src/database.ts`: readiness exige as 23 tabelas cliente com FORCE RLS.
- `venda-api/scripts/webhook-contract.mjs`, `commercial-contract.mjs`, contrato OpenAPI e cliente web gerado.
- `venda-workers/test/billing.test.mjs`: cinco cenários adicionais HTTP/PostgreSQL reais.
- Esta documentação e evidências de execução.

## 3. Contratos e banco

Contrato cliente agora tem 42 caminhos e preserva a fundação. A migração 014 é incremental; não altera checksums anteriores. Cria uma tabela sem leitura direta pela API, com FORCE RLS e acesso apenas pelo executor de cobrança. A API só executa a função de ingestão. O worker de cobrança não pode executar esse entrypoint.

Índice único por ambiente e identificador normalizado impede associação ambígua após o case folding exigido pelo manifest. A função usa SECURITY DEFINER, search_path fixo e privilégios explícitos; EXECUTE público revogado. Nenhum recurso financeiro recebe tenant via body/query/header. Associações são resolvidas no servidor pelo ID do provedor e ambiente.

## 4. Testes

Resultados finais em `evidencias/resultado.json`: API 59 PASS / 0 FAIL (`npm --prefix venda-api test`); cobrança/worker 14 PASS / 0 FAIL (`npm --prefix venda-api run build && node --test venda-workers/test/billing.test.mjs`); contrato OpenAPI válido com 42 caminhos; cliente regenerado idêntico (`npm run generate:web && npm run contract:web`). Builds e compilação TypeScript concluídos. Os testes usam PostgreSQL descartável, API HTTP, IdP de protocolo assinado e transporte externo controlado DEMO_ONLY. Não são testes oficiais de cobrança Mercado Pago.

A primeira execução detectou que a transferência de propriedade exigia RESET ROLE, como nas migrações anteriores. Corrigido antes de aplicar a migração em qualquer banco persistente; testes repetidos. A falha de persistência inicialmente retornou 403 pelo tratamento geral; o endpoint agora converte falhas de armazenamento em 503 e a suíte foi repetida com sucesso. Uma rodada interrompida não é contabilizada como aprovada.

## 5. Segurança e performance

Não foram usados ou publicados tokens reais nesta entrega. Body limitado pelo parser existente a 16 KiB. HMAC é verificado antes de consultar o banco. Replays válidos dentro da janela não repetem a intenção. Falha de persistência retorna erro, permitindo retry; não retorna falso 202.

Nenhuma chamada ao provedor bloqueia o recebimento. Baseline da regressão em Windows/loopback, sessões aquecidas, concorrência 5, 50 GET e 50 POST, dataset DEMO_ONLY: GET p95 118,44 ms; POST p95 156,98 ms; zero erros. Não é carga produtiva acordada. Não foram coletadas métricas RUM ou rede produtiva. Limites de tráfego/WAF, monitoramento, retenção da inbox e operação da fila pendente precisam ser concluídos antes de produção. Um segredo válido autoriza ingestão, não pagamento. HTTPS e isolamento das credenciais por ambiente devem ser verificados no deploy.

## 6. Marca

N/A: nenhuma tela, token, fonte ou asset alterado. Cliente web foi apenas regenerado a partir do contrato; nenhum dado fictício foi inserido na aplicação persistente.

## 7. Bloqueios e backlog

- P0: ambiente HTTPS autorizado e segredo oficial de Webhooks; entrega e retry oficiais ainda não testados.
- P0: consultar parcelas/pagamentos e conferir conta, vínculo à assinatura, ambiente, valor, moeda e estado; implementar estornos e chargebacks.
- P0: materializar e aplicar entitlements/limites a partir de recebimentos comprovados; manter autorização de assinatura distinta de recebimento.
- P0: recuperação de notificações desconhecidas e criações ambíguas, DLQ operacional e alertas.
- P0: demais integrações e infraestrutura continuam no relatório de assinaturas anterior.
- P1: retenção/arquivamento da inbox, dashboard de processamento e rotação do segredo.
- P2: otimizações orientadas por medições de produção.

## 8. Aceite

PASS: 73 testes, contrato, tipos gerados, HMAC, reenvios concorrentes, isolamento, permissões e falha de persistência. N/A: a11y e comparação visual, sem alteração de telas. Webhook oficial ponta a ponta: bloqueado; cobrança completa e plataforma 100% funcional: pendentes. A ingestão local aprovada não substitui esses gates.

## 9. Próxima etapa

Implementar comprovação financeira e consumo dos eventos de pagamento, seguida de aplicação de entitlements. Ativar notificações externas apenas com HTTPS e segredo oficial autorizados.

Documentação oficial consultada em 16/12/2026: [Webhooks e validação de assinatura](https://www.mercadopago.com.br/developers/pt/docs/subscriptions/additional-content/your-integrations/notifications/webhooks) e [eventos de assinaturas](https://www.mercadopago.com.br/developers/en/docs/subscriptions/subscription-notifications).

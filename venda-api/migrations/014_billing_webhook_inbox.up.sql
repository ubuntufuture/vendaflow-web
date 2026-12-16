SET LOCAL ROLE venda_owner;
CREATE UNIQUE INDEX billing_provider_casefold ON venda.billing_subscriptions(environment,lower(provider_id)) WHERE provider_id IS NOT NULL;
CREATE TABLE venda.billing_webhook_inbox (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 environment text NOT NULL CHECK(environment IN ('test','production')),
 event_key text NOT NULL CHECK(event_key ~ '^[a-f0-9]{64}$'),
 resource_id text NOT NULL CHECK(resource_id ~ '^[a-z0-9_-]{1,128}$'),
 topic_hint text NOT NULL CHECK(topic_hint IN ('subscription_preapproval','subscription_authorized_payment','payment')),
 state text NOT NULL CHECK(state IN ('reconcile_queued','pending_lookup','pending_payment_verification')),
 received_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(environment,event_key)
);
ALTER TABLE venda.billing_webhook_inbox ENABLE ROW LEVEL SECURITY;
ALTER TABLE venda.billing_webhook_inbox FORCE ROW LEVEL SECURITY;
CREATE POLICY billing_inbox_executor ON venda.billing_webhook_inbox TO venda_billing_executor USING(true) WITH CHECK(true);
GRANT SELECT,INSERT ON venda.billing_webhook_inbox TO venda_billing_executor;
CREATE FUNCTION venda.accept_billing_webhook(p_environment text,p_key text,p_resource text,p_topic text,p_request uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,venda AS $$
DECLARE inserted uuid; subscription venda.billing_subscriptions;
BEGIN
 IF p_environment NOT IN ('test','production') OR p_key !~ '^[a-f0-9]{64}$' OR p_resource !~ '^[a-z0-9_-]{1,128}$'
 OR p_topic NOT IN ('subscription_preapproval','subscription_authorized_payment','payment') OR p_request IS NULL
 OR p_environment IS NULL OR p_key IS NULL OR p_resource IS NULL OR p_topic IS NULL THEN
  RAISE EXCEPTION 'Invalid notification' USING ERRCODE='22023';
 END IF;
 -- A topic is only an unsigned routing hint. It never authorizes a state change.
 IF p_topic='subscription_preapproval' THEN
  SELECT * INTO subscription FROM venda.billing_subscriptions
   WHERE environment=p_environment AND lower(provider_id)=p_resource FOR UPDATE;
 END IF;
 INSERT INTO venda.billing_webhook_inbox(environment,event_key,resource_id,topic_hint,state)
 VALUES(p_environment,p_key,p_resource,p_topic,
  CASE WHEN p_topic<>'subscription_preapproval' THEN 'pending_payment_verification'
       WHEN subscription.id IS NULL OR subscription.state IN ('cancelled','failed') THEN 'pending_lookup'
       ELSE 'reconcile_queued' END)
 ON CONFLICT(environment,event_key) DO NOTHING RETURNING id INTO inserted;
 IF inserted IS NULL THEN RETURN; END IF;
 IF subscription.id IS NOT NULL AND subscription.state NOT IN ('cancelled','failed') THEN
  INSERT INTO venda.billing_commands(organization_id,subscription_id,actor_id,origin,kind,request_id)
   VALUES(subscription.organization_id,subscription.id,subscription.created_by,'reconciler','reconcile',p_request)
   ON CONFLICT DO NOTHING;
 END IF;
END $$;
RESET ROLE;
ALTER FUNCTION venda.accept_billing_webhook(text,text,text,text,uuid) OWNER TO venda_billing_executor;
REVOKE ALL ON FUNCTION venda.accept_billing_webhook(text,text,text,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION venda.accept_billing_webhook(text,text,text,text,uuid) TO venda_api;

-- Read-only catalog assessment. Function source checks are structural evidence,
-- not behavioral execution; run the isolated fixture for behavioral validation.
with
cols(name,typ,required_not_null,default_pattern) as (values
 ('id','uuid',true,null),('organization_id','uuid',true,null),('repair_request_id','bigint',true,null),
 ('vendor_dispatch_id','uuid',true,null),('vendor_id','uuid',true,null),('token_hash','text',true,null),
 ('status','text',true,'%pending%'),('expires_at','timestamp with time zone',true,null),
 ('created_by_auth_user_id','uuid',true,null),('created_at','timestamp with time zone',true,'%clock_timestamp%'),
 ('submitted_at','timestamp with time zone',false,null),('revoked_at','timestamp with time zone',false,null),
 ('quote_version_id','uuid',false,null),('notes','text',false,null)
),
bad_columns as (
 select c.name from cols c where not exists(select 1 from pg_catalog.pg_attribute a
 left join pg_catalog.pg_attrdef d on d.adrelid=a.attrelid and d.adnum=a.attnum
 where a.attrelid=to_regclass('public.vendor_quote_requests') and a.attname=c.name and a.attnum>0 and not a.attisdropped
 and pg_catalog.format_type(a.atttypid,a.atttypmod)=c.typ and a.attnotnull=c.required_not_null
 and case when c.default_pattern is null then d.oid is null else pg_catalog.pg_get_expr(d.adbin,d.adrelid) like c.default_pattern end)
),
functions(name,signature) as (values
 ('issue_vendor_quote_request','public.issue_vendor_quote_request(uuid,bigint,uuid,uuid,uuid,text)'),
 ('revoke_vendor_quote_request','public.revoke_vendor_quote_request(uuid,uuid,uuid,uuid)'),
 ('inspect_vendor_quote_request','public.inspect_vendor_quote_request(text,boolean)'),
 ('prepare_requested_vendor_quote','public.prepare_requested_vendor_quote(text,uuid,text,bigint,bytea)'),
 ('submit_requested_vendor_quote','public.submit_requested_vendor_quote(text,uuid,uuid,uuid,timestamp with time zone,timestamp with time zone,date,text,jsonb,text,bigint,bytea,text)'),
 ('publish_vendor_quote_to_owner','public.publish_vendor_quote_to_owner(uuid,bigint,uuid,uuid,uuid,numeric,uuid,text,text,bigint,boolean)')
),
fns as (select f.*,to_regprocedure(f.signature) oid from functions f),
fk_expected(cols,parent,parent_cols) as (values
 (array['organization_id'],'organizations',array['id']),
 (array['organization_id','repair_request_id'],'repair_requests',array['organization_id','id']),
 (array['organization_id','vendor_dispatch_id'],'repair_vendor_dispatches',array['organization_id','id']),
 (array['organization_id','vendor_id'],'repair_vendors',array['organization_id','id']),
 (array['organization_id','created_by_auth_user_id'],'organization_members',array['organization_id','auth_user_id']),
 (array['organization_id','quote_version_id'],'vendor_quote_versions',array['organization_id','id'])
),
missing_fk as (
 select f.* from fk_expected f where not exists(select 1 from pg_catalog.pg_constraint c
 where c.conrelid=to_regclass('public.vendor_quote_requests') and c.confrelid=to_regclass('public.'||f.parent) and c.contype='f' and c.convalidated
 and (select array_agg(a.attname::text order by x.ord) from unnest(c.conkey) with ordinality x(n,ord) join pg_catalog.pg_attribute a on a.attrelid=c.conrelid and a.attnum=x.n)=f.cols
 and (select array_agg(a.attname::text order by x.ord) from unnest(c.confkey) with ordinality x(n,ord) join pg_catalog.pg_attribute a on a.attrelid=c.confrelid and a.attnum=x.n)=f.parent_cols)
),
idx as (select c.relname,i.indisunique,i.indisvalid,pg_catalog.pg_get_indexdef(i.indexrelid) definition,pg_catalog.pg_get_expr(i.indpred,i.indrelid) predicate
 from pg_catalog.pg_index i join pg_catalog.pg_class c on c.oid=i.indexrelid join pg_catalog.pg_namespace n on n.oid=c.relnamespace where n.nspname='public'),
constraint_defs as (select c.contype,pg_catalog.pg_get_constraintdef(c.oid) definition,c.conname from pg_catalog.pg_constraint c
 where c.conrelid=to_regclass('public.vendor_quote_requests') and c.convalidated),
checks(section,ok,details,ord) as (
 select 'schema_columns',not exists(select 1 from bad_columns),jsonb_build_object('missing_or_incorrect',coalesce((select jsonb_agg(name) from bad_columns),'[]'::jsonb)),1
 union all select 'constraints',
 not exists(select 1 from missing_fk) and
 exists(select 1 from constraint_defs where contype='p' and definition='PRIMARY KEY (id)') and
 exists(select 1 from constraint_defs where contype='u' and definition='UNIQUE (token_hash)') and
 exists(select 1 from constraint_defs where contype='u' and definition='UNIQUE (organization_id, id)') and
 exists(select 1 from constraint_defs where contype='c' and definition like '%pending%' and definition like '%submitted%' and definition like '%revoked%') and
 exists(select 1 from constraint_defs where contype='c' and definition like '%expires_at > created_at%') and
 exists(select 1 from constraint_defs where contype='c' and definition like '%submitted_at%' and definition like '%quote_version_id%') and
 exists(select 1 from constraint_defs where contype='c' and definition like '%revoked_at%' and definition like '%status%') and
 exists(select 1 from constraint_defs where contype='c' and definition like '%token_hash%' and definition like '%64%') and
 exists(select 1 from pg_catalog.pg_constraint where conrelid=to_regclass('public.owner_report_estimate_files') and conname='owner_estimate_vendor_quote_fk' and contype='f' and convalidated and confrelid=to_regclass('public.vendor_quote_versions')),
 jsonb_build_object('missing_fk',coalesce((select jsonb_agg(parent||':'||array_to_string(cols,',')) from missing_fk),'[]'::jsonb)),2
 union all select 'indexes',
 exists(select 1 from idx where relname='vendor_quote_requests_one_pending' and indisunique and indisvalid and definition like '%(organization_id, vendor_dispatch_id)%' and predicate like '%pending%') and
 exists(select 1 from idx where relname='owner_estimate_vendor_quote_once' and indisunique and indisvalid and definition like '%(organization_id, owner_report_id, source_vendor_quote_id)%' and predicate like '%source_vendor_quote_id IS NOT NULL%' and predicate like '%deleted_at IS NULL%') and
 exists(select 1 from constraint_defs where contype='u' and definition='UNIQUE (token_hash)'),
 jsonb_build_object('indexes',coalesce((select jsonb_agg(jsonb_build_object('name',relname,'definition',definition)) from idx where relname in ('vendor_quote_requests_one_pending','owner_estimate_vendor_quote_once')),'[]'::jsonb)),3
 union all select 'rls_and_policies',exists(select 1 from pg_catalog.pg_class where oid=to_regclass('public.vendor_quote_requests') and relrowsecurity and not relforcerowsecurity) and
 not exists(select 1 from pg_catalog.pg_policy where polrelid=to_regclass('public.vendor_quote_requests')),
 jsonb_build_object('rls',coalesce((select relrowsecurity from pg_catalog.pg_class where oid=to_regclass('public.vendor_quote_requests')),false),'forced',coalesce((select relforcerowsecurity from pg_catalog.pg_class where oid=to_regclass('public.vendor_quote_requests')),false)),4
 union all select 'acl',
 to_regclass('public.vendor_quote_requests') is not null and
 (select count(*)=3 from pg_catalog.pg_roles where rolname in ('anon','authenticated','service_role')) and
 not exists(select 1 from pg_catalog.pg_roles r where r.rolname in ('anon','authenticated') and exists(select 1 from unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p(priv) where has_table_privilege(r.oid,to_regclass('public.vendor_quote_requests'),p.priv))) and
 exists(select 1 from pg_catalog.pg_roles r where r.rolname='service_role' and has_table_privilege(r.oid,to_regclass('public.vendor_quote_requests'),'SELECT') and not has_table_privilege(r.oid,to_regclass('public.vendor_quote_requests'),'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')),
 jsonb_build_object('contract','browser roles no table privileges; service role SELECT only'),5
 union all select 'functions',not exists(select 1 from fns where oid is null),jsonb_build_object('missing',coalesce((select jsonb_agg(signature) from fns where oid is null),'[]'::jsonb)),6
 union all select 'function_security',not exists(select 1 from fns f left join pg_catalog.pg_proc p on p.oid=f.oid
 where p.oid is null or not p.prosecdef or not ('search_path=""'=any(p.proconfig)) or
 not exists(select 1 from pg_catalog.pg_roles r where r.rolname='service_role' and has_function_privilege(r.oid,p.oid,'EXECUTE')) or
 exists(select 1 from pg_catalog.pg_roles r where r.rolname in ('anon','authenticated') and has_function_privilege(r.oid,p.oid,'EXECUTE'))),
 jsonb_build_object('functions',coalesce((select jsonb_agg(jsonb_build_object('signature',f.signature,'owner',pg_catalog.pg_get_userbyid(p.proowner),'security_definer',p.prosecdef,'config',p.proconfig)) from fns f left join pg_catalog.pg_proc p on p.oid=f.oid),'[]'::jsonb)),7
 union all select 'token_contract',not exists(select 1 from bad_columns where name in ('token_hash','expires_at','status','submitted_at','revoked_at')) and
 not exists(select 1 from pg_catalog.pg_attribute where attrelid=to_regclass('public.vendor_quote_requests') and attname in ('token','plaintext_token','token_plaintext') and attnum>0 and not attisdropped) and
 exists(select 1 from fns f join pg_catalog.pg_proc p on p.oid=f.oid where f.name='inspect_vendor_quote_request' and p.prosrc like '%expires_at%' and p.prosrc like '%revoked%' and p.prosrc like '%submitted%'),
 jsonb_build_object('verification','catalog and function source; behavior requires fixture'),8
 union all select 'owner_report_transfer_contract',
 (select count(*)=4 from pg_catalog.pg_attribute a where a.attrelid=to_regclass('public.owner_report_estimate_files') and not a.attisdropped and
 ((a.attname in ('source_vendor_quote_id','source_vendor_quote_file_id') and a.atttypid='uuid'::regtype) or (a.attname='source_vendor_quote_sha256' and a.atttypid='bytea'::regtype) or (a.attname='source_vendor_quote_public_amount' and a.atttypid='bigint'::regtype))) and
 exists(select 1 from pg_catalog.pg_attribute where attrelid=to_regclass('public.owner_reports') and attname='estimated_amount' and atttypid='bigint'::regtype and not attisdropped) and
 exists(select 1 from idx where relname='owner_estimate_vendor_quote_once' and indisunique and indisvalid and predicate like '%deleted_at IS NULL%') and
 exists(select 1 from fns f join pg_catalog.pg_proc p on p.oid=f.oid where f.name='publish_vendor_quote_to_owner' and p.prosrc like '%OWNER_DISCLOSURE_CONFLICT%' and p.prosrc like '%source_vendor_quote_public_amount%' and p.prosrc like '%source_vendor_quote_sha256%' and p.prosrc like '%p_confirm%'),
 jsonb_build_object('verification','catalog and function source; retry and disclosure behavior requires fixture'),9
 union all select 'existing_vendor_quote_preserved',
 to_regclass('public.vendor_quote_versions') is not null and to_regclass('public.vendor_quote_lines') is not null and to_regclass('public.vendor_quote_files') is not null and to_regclass('public.owner_reports') is not null and
 to_regprocedure('public.prepare_vendor_quote_upload(uuid,bigint,uuid,uuid,uuid,timestamptz,text,bigint,bytea)') is not null and
 to_regprocedure('public.record_vendor_quote_revision(uuid,uuid,uuid,uuid,uuid,uuid,timestamptz,timestamptz,date,text,text,jsonb,text,bigint,bytea)') is not null,
 jsonb_build_object('verification','object existence and signature only'),10
),
summary as (select bool_and(ok) ready,coalesce(jsonb_agg(section order by ord) filter(where not ok),'[]'::jsonb) failed from checks)
select section,all_match,details,overall_ready,failed_sections from (
 select c.section,c.ok all_match,c.details,s.ready overall_ready,s.failed failed_sections,c.ord from checks c cross join summary s
 union all select 'overall',s.ready,jsonb_build_object('passed_sections',(select count(*) from checks where ok),'total_sections',10),s.ready,s.failed,11 from summary s
) result order by ord;

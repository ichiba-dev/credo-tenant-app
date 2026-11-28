-- Read-only diagnostic, not a migration approval. Policy string literals are
-- redacted to avoid exposing embedded secrets; review original expressions securely.
-- The embedded preflight is a snapshot; regenerate this diagnostic if it changes.
with preflight as (
-- Read-only; catalog checks never reference a planned object as a relation.
with
required(table_name, column_name, type_name, must_not_null) as (values
 ('organizations','id','uuid',true),('organizations','name','text',false),
 ('organization_members','organization_id','uuid',true),('organization_members','auth_user_id','uuid',true),
 ('organization_members','is_active','boolean',false),('organization_members','role','text',false),
 ('repair_requests','id','bigint',true),('repair_requests','organization_id','uuid',true),
 ('repair_vendors','id','uuid',true),('repair_vendors','organization_id','uuid',true),('repair_vendors','is_active','boolean',false),
 ('repair_vendor_dispatches','id','uuid',true),('repair_vendor_dispatches','organization_id','uuid',true),
 ('repair_vendor_dispatches','repair_request_id','bigint',true),('repair_vendor_dispatches','vendor_id','uuid',true),('repair_vendor_dispatches','status','text',false),
 ('vendor_quote_versions','id','uuid',true),('vendor_quote_versions','organization_id','uuid',true),
 ('vendor_quote_versions','dispatch_id','uuid',true),('vendor_quote_versions','request_id','uuid',true),
 ('vendor_quote_versions','source_lines','jsonb',true),('vendor_quote_versions','valid_until','date',false),('vendor_quote_versions','vendor_quote_number','text',false),
 ('vendor_quote_lines','id','uuid',true),('vendor_quote_lines','organization_id','uuid',true),('vendor_quote_lines','quote_version_id','uuid',true),
 ('vendor_quote_files','id','uuid',true),('vendor_quote_files','organization_id','uuid',true),('vendor_quote_files','quote_version_id','uuid',true),
 ('vendor_quote_files','original_filename','text',true),('vendor_quote_files','file_size','bigint',true),('vendor_quote_files','content_sha256','bytea',true),
 ('vendor_quote_uploads','organization_id','uuid',true),('vendor_quote_uploads','request_id','uuid',true),('vendor_quote_uploads','received_at','timestamp with time zone',true),
 ('owner_reports','id','uuid',true),('owner_reports','organization_id','uuid',true),('owner_reports','repair_request_id','bigint',false),('owner_reports','estimated_amount','numeric',false),
 ('owner_report_estimate_files','id','uuid',true),('owner_report_estimate_files','organization_id','uuid',true),
 ('owner_report_estimate_files','repair_request_id','bigint',false),('owner_report_estimate_files','owner_report_id','uuid',false),
 ('owner_report_estimate_files','storage_path','text',false),('owner_report_estimate_files','original_filename','text',false),
 ('owner_report_estimate_files','mime_type','text',false),('owner_report_estimate_files','file_size','bigint',false),
 ('owner_report_estimate_files','sort_order','integer',false),('owner_report_estimate_files','uploaded_by','uuid',false),('owner_report_estimate_files','deleted_at','timestamp with time zone',false)
),
missing_columns as (
 select r.* from required r
 where not exists (select 1 from pg_catalog.pg_attribute a join pg_catalog.pg_class c on c.oid=a.attrelid
 join pg_catalog.pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relname=r.table_name and a.attname=r.column_name and a.attnum>0 and not a.attisdropped
 and pg_catalog.format_type(a.atttypid,a.atttypmod)=r.type_name and (not r.must_not_null or a.attnotnull))
),
keys(table_name, columns) as (values
 ('organizations',array['id']),('organization_members',array['organization_id','auth_user_id']),
 ('repair_requests',array['organization_id','id']),('repair_vendors',array['organization_id','id']),
 ('repair_vendor_dispatches',array['organization_id','id']),('vendor_quote_versions',array['organization_id','id'])
),
missing_keys as (
 select k.* from keys k where not exists (
 select 1 from pg_catalog.pg_index i join pg_catalog.pg_class c on c.oid=i.indrelid join pg_catalog.pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relname=k.table_name and i.indisunique and i.indisvalid and i.indimmediate and i.indpred is null and i.indexprs is null
 and i.indnkeyatts=cardinality(k.columns)
 and (select array_agg(a.attname::text order by x.ord) from unnest(i.indkey) with ordinality x(attnum,ord)
 join pg_catalog.pg_attribute a on a.attrelid=c.oid and a.attnum=x.attnum where x.ord<=i.indnkeyatts)=k.columns)
),
contract_keys(section,table_name,columns,primary_required) as (values
 ('vendor','vendor_quote_versions',array['id'],true),
 ('vendor','vendor_quote_lines',array['id'],true),
 ('vendor','vendor_quote_files',array['id'],true),
 ('vendor','vendor_quote_versions',array['organization_id','dispatch_id','revision_no'],false),
 ('vendor','vendor_quote_versions',array['organization_id','request_id'],false),
 ('vendor','vendor_quote_lines',array['organization_id','quote_version_id','line_no'],false),
 ('vendor','vendor_quote_files',array['organization_id','quote_version_id'],false),
 ('owner','owner_reports',array['id'],true),
 ('owner','owner_report_estimate_files',array['id'],true),
 ('owner','vendor_quote_versions',array['organization_id','id'],false)
),
missing_contract_keys as (
 select k.* from contract_keys k where not exists (
 select 1 from pg_catalog.pg_index i
 where i.indrelid=to_regclass('public.'||k.table_name) and i.indisunique and i.indisvalid and i.indimmediate
 and (not k.primary_required or i.indisprimary) and i.indpred is null and i.indexprs is null
 and i.indnkeyatts=cardinality(k.columns)
 and (select array_agg(a.attname::text order by x.ord) from unnest(i.indkey) with ordinality x(attnum,ord)
 join pg_catalog.pg_attribute a on a.attrelid=i.indrelid and a.attnum=x.attnum where x.ord<=i.indnkeyatts)=k.columns)
),
contract_fks(section,source_table,source_columns,target_table,target_columns) as (values
 ('vendor','vendor_quote_versions',array['organization_id','dispatch_id'],'repair_vendor_dispatches',array['organization_id','id']),
 ('vendor','vendor_quote_lines',array['organization_id','quote_version_id'],'vendor_quote_versions',array['organization_id','id']),
 ('vendor','vendor_quote_files',array['organization_id','quote_version_id'],'vendor_quote_versions',array['organization_id','id'])
),
missing_contract_fks as (
 select f.* from contract_fks f where not exists (
 select 1 from pg_catalog.pg_constraint c where c.contype='f' and c.convalidated
 and c.conrelid=to_regclass('public.'||f.source_table) and c.confrelid=to_regclass('public.'||f.target_table)
 and (select array_agg(a.attname::text order by x.ord) from unnest(c.conkey) with ordinality x(attnum,ord)
 join pg_catalog.pg_attribute a on a.attrelid=c.conrelid and a.attnum=x.attnum)=f.source_columns
 and (select array_agg(a.attname::text order by x.ord) from unnest(c.confkey) with ordinality x(attnum,ord)
 join pg_catalog.pg_attribute a on a.attrelid=c.confrelid and a.attnum=x.attnum)=f.target_columns)
),
-- Recognize unconditional and bucket-only grants. Complex policy expressions need
-- separate review; text inspection cannot prove arbitrary SQL functions safe.
browser_policies as (
 select p.polname,p.polcmd,
 regexp_replace(lower(coalesce(pg_catalog.pg_get_expr(p.polqual,p.polrelid),'')),'[()[:space:]]','','g') as using_expr,
 regexp_replace(lower(coalesce(pg_catalog.pg_get_expr(p.polwithcheck,p.polrelid),pg_catalog.pg_get_expr(p.polqual,p.polrelid),'')),'[()[:space:]]','','g') as check_expr
 from pg_catalog.pg_policy p
 where p.polrelid=to_regclass('storage.objects') and p.polpermissive
 and exists(select 1 from unnest(p.polroles) pr(role_oid)
 where pr.role_oid=0 or exists(select 1 from pg_catalog.pg_roles r where r.rolname in ('anon','authenticated') and pg_catalog.pg_has_role(r.oid,pr.role_oid,'MEMBER')))
),
unsafe_policies as (
 select polname,polcmd from browser_policies
 where (polcmd in ('r','d','w','*') and (using_expr in ('true','bucket_id=''vendor-quotes''::text','bucket_id=''vendor-quotes''','''vendor-quotes''::text=bucket_id','''vendor-quotes''=bucket_id')
 or using_expr ~ '^auth.role(=|::text=)''authenticated''(::text)?$'))
 or (polcmd in ('a','w','*') and (check_expr in ('true','bucket_id=''vendor-quotes''::text','bucket_id=''vendor-quotes''','''vendor-quotes''::text=bucket_id','''vendor-quotes''=bucket_id')
 or check_expr ~ '^auth.role(=|::text=)''authenticated''(::text)?$'))
),
collision_names(name) as (values
 ('vendor_quote_requests'),('vendor_quote_requests_pkey'),('vendor_quote_requests_token_hash_key'),
 ('vendor_quote_requests_organization_id_id_key'),('vendor_quote_requests_one_pending'),('owner_estimate_vendor_quote_once')
),
function_names(name) as (values ('issue_vendor_quote_request'),('revoke_vendor_quote_request'),('inspect_vendor_quote_request'),('prepare_requested_vendor_quote'),('submit_requested_vendor_quote'),('publish_vendor_quote_to_owner')),
collisions as (
 select 'relation '||c.relname as name from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid=c.relnamespace join collision_names x on x.name=c.relname where n.nspname='public'
 union all select 'function '||p.proname from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace join function_names x on x.name=p.proname where n.nspname='public'
 union all select 'constraint '||co.conname from pg_catalog.pg_constraint co join pg_catalog.pg_namespace n on n.oid=co.connamespace
 where n.nspname='public' and co.conname in ('owner_estimate_vendor_quote_fk','vendor_quote_requests_pkey','vendor_quote_requests_token_hash_key','vendor_quote_requests_organization_id_id_key','vendor_quote_requests_organization_id_fkey','vendor_quote_requests_organization_id_repair_request_id_fkey','vendor_quote_requests_organization_id_vendor_dispatch_id_fkey','vendor_quote_requests_organization_id_vendor_id_fkey','vendor_quote_requests_organization_id_created_by_auth_user_id_fkey','vendor_quote_requests_organization_id_quote_version_id_fkey')
 union all select 'column owner_report_estimate_files.source_vendor_quote_id' from pg_catalog.pg_attribute a where a.attrelid=to_regclass('public.owner_report_estimate_files') and a.attname='source_vendor_quote_id' and not a.attisdropped
),
storage_columns_ok as (
 select count(*)=7 as ok from (values ('buckets','id','text'),('buckets','public','boolean'),('buckets','file_size_limit','bigint'),('buckets','allowed_mime_types','text[]'),
 ('objects','bucket_id','text'),('objects','name','text'),('objects','metadata','jsonb')) v(t,c,typ)
 where exists(select 1 from pg_catalog.pg_attribute a join pg_catalog.pg_class cl on cl.oid=a.attrelid join pg_catalog.pg_namespace n on n.oid=cl.relnamespace
 where n.nspname='storage' and cl.relname=v.t and a.attname=v.c and a.attnum>0 and not a.attisdropped and pg_catalog.format_type(a.atttypid,a.atttypmod)=v.typ)
),
bucket_check as (
 select case when ok and coalesce(has_table_privilege(current_user,to_regclass('storage.buckets'),'SELECT'),false) then
 (select cardinality(xpath('//ok',pg_catalog.query_to_xml(
 'select 1 as ok where exists(select 1 from storage.buckets where id=''vendor-quotes'' and public is false and file_size_limit=15728640 and allowed_mime_types=array[''application/pdf'']::text[]) and exists(select 1 from storage.buckets where id=''owner-estimates'' and public is false and ''application/pdf''=any(allowed_mime_types))',false,false,'')))>0)
 else false end as ok from storage_columns_ok
),
checks(section, ok, details, ord) as (
 select 'required_schema',not exists(select 1 from missing_columns),coalesce((select jsonb_agg(table_name||'.'||column_name||' expected '||type_name order by table_name,column_name) from missing_columns),'[]'::jsonb),1
 union all select 'existing_vendor_quote_contract',
 to_regprocedure('public.prepare_vendor_quote_upload(uuid,bigint,uuid,uuid,uuid,timestamptz,text,bigint,bytea)') is not null
 and to_regprocedure('public.record_vendor_quote_revision(uuid,uuid,uuid,uuid,uuid,uuid,timestamptz,timestamptz,date,text,text,jsonb,text,bigint,bytea)') is not null
 and not exists(select 1 from missing_columns where table_name like 'vendor_quote_%')
 and not exists(select 1 from missing_contract_keys where section='vendor')
 and not exists(select 1 from missing_contract_fks where section='vendor'),
 jsonb_build_object('prepare_exists',to_regprocedure('public.prepare_vendor_quote_upload(uuid,bigint,uuid,uuid,uuid,timestamptz,text,bigint,bytea)') is not null,'record_exists',to_regprocedure('public.record_vendor_quote_revision(uuid,uuid,uuid,uuid,uuid,uuid,timestamptz,timestamptz,date,text,text,jsonb,text,bigint,bytea)') is not null,
 'missing_keys',coalesce((select jsonb_agg(table_name||'('||array_to_string(columns,',')||')') from missing_contract_keys where section='vendor'),'[]'::jsonb),
 'missing_fks',coalesce((select jsonb_agg(source_table||'('||array_to_string(source_columns,',')||')') from missing_contract_fks where section='vendor'),'[]'::jsonb)),2
 union all select 'planned_object_collisions',not exists(select 1 from collisions),coalesce((select jsonb_agg(name order by name) from collisions),'[]'::jsonb),3
 union all select 'organization_keys_and_fk_prerequisites',not exists(select 1 from missing_keys),coalesce((select jsonb_agg(table_name||'('||array_to_string(columns,',')||')' order by table_name) from missing_keys),'[]'::jsonb),4
 union all select 'storage_and_acl_prerequisites',b.ok and exists(select 1 from pg_catalog.pg_roles where rolname='service_role') and
 (select count(*)=2 and bool_and(not rolbypassrls and not rolsuper) from pg_catalog.pg_roles where rolname in ('anon','authenticated')) and
 exists(select 1 from pg_catalog.pg_class where oid=to_regclass('storage.objects') and relrowsecurity) and not exists(select 1 from unsafe_policies),
 jsonb_build_object('storage_columns',s.ok,'private_buckets',b.ok,'service_role_exists',exists(select 1 from pg_catalog.pg_roles where rolname='service_role'),
 'storage_objects_rls',exists(select 1 from pg_catalog.pg_class where oid=to_regclass('storage.objects') and relrowsecurity),
 'browser_roles_no_bypass', (select count(*)=2 and bool_and(not rolbypassrls and not rolsuper) from pg_catalog.pg_roles where rolname in ('anon','authenticated')),
 'unsafe_policies',coalesce((select jsonb_agg(polname) from unsafe_policies),'[]'::jsonb)),5 from bucket_check b cross join storage_columns_ok s
 union all select 'owner_report_compatibility',not exists(select 1 from missing_columns where table_name in ('owner_reports','owner_report_estimate_files')) and not exists(select 1 from collisions where name like 'column owner_report%' or name like '%owner_estimate%') and not exists(select 1 from missing_contract_keys where section='owner'),
 jsonb_build_object('missing_columns',coalesce((select jsonb_agg(table_name||'.'||column_name) from missing_columns where table_name in ('owner_reports','owner_report_estimate_files')),'[]'::jsonb),
 'missing_keys',coalesce((select jsonb_agg(table_name||'('||array_to_string(columns,',')||')') from missing_contract_keys where section='owner'),'[]'::jsonb)),6
 union all select 'token_state_prerequisites',not exists(select 1 from missing_columns where table_name in ('organization_members','repair_vendor_dispatches','vendor_quote_uploads')) and not exists(select 1 from missing_keys where table_name in ('organization_members','repair_vendor_dispatches')),
 jsonb_build_object('token_storage','sha256 hex supplied by application; no database crypto extension required'),7
),
summary as (select bool_and(ok) ready,coalesce(jsonb_agg(section order by ord) filter(where not ok),'[]'::jsonb) failed from checks)
select section,all_match,details,overall_ready,failed_sections from (
 select c.section,c.ok as all_match,c.details,s.ready as overall_ready,s.failed as failed_sections,c.ord from checks c cross join summary s
 union all select 'overall',s.ready,jsonb_build_object('passed_sections',(select count(*) from checks where ok),'total_sections',7),s.ready,s.failed,8 from summary s
) result order by ord
),
target_tables(table_name) as (values
 ('owner_reports'),('owner_report_recipients'),('owner_report_estimate_files'),
 ('repair_requests'),('organizations'),('organization_members'),
 ('repair_vendors'),('repair_vendor_dispatches'),('vendor_quote_versions'),
 ('vendor_quote_lines'),('vendor_quote_files'),('vendor_quote_uploads')
),
objects as (
 select t.table_name,c.oid,c.relkind,c.relrowsecurity,c.relforcerowsecurity
 from target_tables t left join pg_catalog.pg_namespace n on n.nspname='public'
 left join pg_catalog.pg_class c on c.relnamespace=n.oid and c.relname=t.table_name and c.relkind in ('r','p','v','m','f')
),
policies as (
 select p.oid,p.polname,p.polcmd,p.polpermissive,p.polroles,p.polrelid,
 pg_catalog.pg_get_expr(p.polqual,p.polrelid) qual,
 pg_catalog.pg_get_expr(p.polwithcheck,p.polrelid) with_check
 from pg_catalog.pg_policy p where p.polrelid=to_regclass('storage.objects')
),
policy_details as (
 select jsonb_build_object(
 'policyname',p.polname,
 'roles',(select coalesce(jsonb_agg(case when x.role_oid=0 then 'PUBLIC' else r.rolname end order by x.ord),'[]'::jsonb)
          from unnest(p.polroles) with ordinality x(role_oid,ord) left join pg_catalog.pg_roles r on r.oid=x.role_oid),
 'cmd',case p.polcmd when 'r' then 'SELECT' when 'a' then 'INSERT' when 'w' then 'UPDATE' when 'd' then 'DELETE' else 'ALL' end,
 'permissive',p.polpermissive,
 'qual',regexp_replace(p.qual,$literal$'(?:[^']|'')*'$literal$,'[literal redacted]','g'),
 'with_check',regexp_replace(p.with_check,$literal$'(?:[^']|'')*'$literal$,'[literal redacted]','g'),
 'browser_role_applies',exists(select 1 from unnest(p.polroles) x(role_oid)
   where x.role_oid=0 or exists(select 1 from pg_catalog.pg_roles r where r.rolname in ('anon','authenticated') and pg_catalog.pg_has_role(r.oid,x.role_oid,'MEMBER'))),
 'vendor_quotes_mention',coalesce(p.qual,'') ilike '%vendor-quotes%' or coalesce(p.with_check,'') ilike '%vendor-quotes%',
 'vendor_quotes_exclusive_not_proven',true,'expression_literals_redacted',true,
 'literal_true',coalesce(p.qual,'') ~* '^\s*\(*\s*true\s*\)*\s*$' or coalesce(p.with_check,'') ~* '^\s*\(*\s*true\s*\)*\s*$',
 'function_dependency_detected',exists(select 1 from pg_catalog.pg_depend d where d.classid='pg_catalog.pg_policy'::regclass and d.objid=p.oid and d.refclassid='pg_catalog.pg_proc'::regclass)
 ) item,p.polname
 from policies p
),
policy_functions as (
 select distinct p.oid policy_oid,p.polname,f.oid function_oid
 from policies p join pg_catalog.pg_depend d on d.classid='pg_catalog.pg_policy'::regclass and d.objid=p.oid and d.refclassid='pg_catalog.pg_proc'::regclass
 join pg_catalog.pg_proc f on f.oid=d.refobjid
 join pg_catalog.pg_namespace n on n.oid=f.pronamespace
 where n.nspname not in ('pg_catalog','information_schema') and f.prokind='f'
),
function_details as (
 select jsonb_build_object('policyname',pf.polname,'schema',n.nspname,'function',f.proname,
 'signature',f.oid::regprocedure::text,'owner',pg_catalog.pg_get_userbyid(f.proowner),
 'security_definer',f.prosecdef,'volatility',case f.provolatile when 'i' then 'immutable' when 's' then 'stable' else 'volatile' end,
 'search_path_settings',(select coalesce(jsonb_agg(x.setting),'[]'::jsonb) from unnest(f.proconfig) x(setting) where x.setting like 'search_path=%'),
 'acl',coalesce(f.proacl,pg_catalog.acldefault('f',f.proowner)),'definition_md5',md5(pg_catalog.pg_get_functiondef(f.oid)),
 'review','Direct catalog dependency only; review transitive and dynamic calls separately.') item,pf.polname,n.nspname,f.proname
 from policy_functions pf join pg_catalog.pg_proc f on f.oid=pf.function_oid join pg_catalog.pg_namespace n on n.oid=f.pronamespace
),
schema_details as (
 select jsonb_build_object('table',o.table_name,'exists',o.oid is not null,'kind',o.relkind,
 'rls_enabled',o.relrowsecurity,'rls_forced',o.relforcerowsecurity,
 'columns',coalesce((select jsonb_agg(jsonb_build_object('name',a.attname,'type',pg_catalog.format_type(a.atttypid,a.atttypmod),
 'nullable',not a.attnotnull) order by a.attnum)
 from pg_catalog.pg_attribute a where a.attrelid=o.oid and a.attnum>0 and not a.attisdropped),'[]'::jsonb)) item,o.table_name
 from objects o
),
constraint_details as (
 select jsonb_build_object('table',o.table_name,'name',c.conname,'kind',case c.contype when 'p' then 'PRIMARY KEY' when 'u' then 'UNIQUE' else 'FOREIGN KEY' end,
 'columns',(select jsonb_agg(a.attname order by x.ord) from unnest(c.conkey) with ordinality x(attnum,ord) join pg_catalog.pg_attribute a on a.attrelid=c.conrelid and a.attnum=x.attnum),
 'referenced_table',case when c.contype='f' then c.confrelid::regclass::text end,
 'referenced_columns',case when c.contype='f' then (select jsonb_agg(a.attname order by x.ord) from unnest(c.confkey) with ordinality x(attnum,ord) join pg_catalog.pg_attribute a on a.attrelid=c.confrelid and a.attnum=x.attnum) end,
 'validated',c.convalidated,'deferrable',c.condeferrable,'initially_deferred',c.condeferred,
 'on_update',case c.confupdtype when 'a' then 'NO ACTION' when 'r' then 'RESTRICT' when 'c' then 'CASCADE' when 'n' then 'SET NULL' when 'd' then 'SET DEFAULT' end,
 'on_delete',case c.confdeltype when 'a' then 'NO ACTION' when 'r' then 'RESTRICT' when 'c' then 'CASCADE' when 'n' then 'SET NULL' when 'd' then 'SET DEFAULT' end) item,o.table_name,c.conname
 from objects o join pg_catalog.pg_constraint c on c.conrelid=o.oid and c.contype in ('p','u','f')
),
-- The first six FKs belong to the planned request table; the last is ALTER TABLE.
-- Child columns and types below come directly from the migration declaration.
fk_specs(constraint_name,child_table,child_columns,parent_table,parent_columns,child_types,owner_dependency) as (values
 ('vendor_quote_requests_organization_id_fkey','vendor_quote_requests',array['organization_id'],'organizations',array['id'],array['uuid'],false),
 ('vendor_quote_requests_organization_id_repair_request_id_fkey','vendor_quote_requests',array['organization_id','repair_request_id'],'repair_requests',array['organization_id','id'],array['uuid','bigint'],false),
 ('vendor_quote_requests_organization_id_vendor_dispatch_id_fkey','vendor_quote_requests',array['organization_id','vendor_dispatch_id'],'repair_vendor_dispatches',array['organization_id','id'],array['uuid','uuid'],false),
 ('vendor_quote_requests_organization_id_vendor_id_fkey','vendor_quote_requests',array['organization_id','vendor_id'],'repair_vendors',array['organization_id','id'],array['uuid','uuid'],false),
 ('vendor_quote_requests_organization_id_created_by_auth_user_id_fkey','vendor_quote_requests',array['organization_id','created_by_auth_user_id'],'organization_members',array['organization_id','auth_user_id'],array['uuid','uuid'],false),
 ('vendor_quote_requests_organization_id_quote_version_id_fkey','vendor_quote_requests',array['organization_id','quote_version_id'],'vendor_quote_versions',array['organization_id','id'],array['uuid','uuid'],false),
 ('owner_estimate_vendor_quote_fk','owner_report_estimate_files',array['organization_id','source_vendor_quote_id'],'vendor_quote_versions',array['organization_id','id'],array['uuid','uuid'],true)
),
fk_evidence as (
 select f.*,
 exists(select 1 from pg_catalog.pg_index i where i.indrelid=to_regclass('public.'||f.parent_table)
 and i.indisunique and i.indisvalid and i.indimmediate and i.indpred is null and i.indexprs is null and i.indnkeyatts=cardinality(f.parent_columns)
 and (select array_agg(a.attname::text order by x.ord) from unnest(i.indkey) with ordinality x(attnum,ord)
 join pg_catalog.pg_attribute a on a.attrelid=i.indrelid and a.attnum=x.attnum where x.ord<=i.indnkeyatts)=f.parent_columns) parent_key_exists,
 (select array_agg(pg_catalog.format_type(a.atttypid,a.atttypmod) order by x.ord)
 from unnest(f.parent_columns) with ordinality x(col,ord)
 left join pg_catalog.pg_attribute a on a.attrelid=to_regclass('public.'||f.parent_table) and a.attname=x.col and a.attnum>0 and not a.attisdropped)=f.child_types parent_types_match,
 case when f.owner_dependency then exists(select 1 from pg_catalog.pg_attribute a
 where a.attrelid=to_regclass('public.owner_report_estimate_files') and a.attname='organization_id' and a.attnum>0 and not a.attisdropped and pg_catalog.format_type(a.atttypid,a.atttypmod)='uuid')
 else true end child_existing_type_matches
 from fk_specs f
),
fk_details as (
 select jsonb_build_object('classification','migration_required','constraint_name',constraint_name,'child_table',child_table,'child_columns',child_columns,
 'parent_table',parent_table,'parent_columns',parent_columns,'required_parent_key','non-partial immediate PRIMARY KEY or UNIQUE',
 'parent_key_exists',parent_key_exists,'parent_types_match',coalesce(parent_types_match,false),
 'existing_child_type_matches',child_existing_type_matches,'organization_scoped','organization_id'=any(child_columns),
 'fk_prerequisites_satisfied',parent_key_exists and coalesce(parent_types_match,false) and child_existing_type_matches,
 'note','Names other than owner_estimate_vendor_quote_fk are generated by PostgreSQL and can be shortened; FK prerequisites do not prove the whole migration is applicable.') item,constraint_name
 from fk_evidence
),
summary as (
 select (select all_match from preflight where section='overall') automated_preflight_ready,
 coalesce((select all_match from preflight where section='owner_report_compatibility'),false)
 and coalesce((select bool_and(parent_key_exists and coalesce(parent_types_match,false) and child_existing_type_matches) from fk_evidence where owner_dependency),false) owner_report_dependency_ready
),
results as (
 select 1 ord,'storage_policies' section,jsonb_build_object('storage_objects_exists',to_regclass('storage.objects') is not null,
 'policies',coalesce((select jsonb_agg(item order by polname) from policy_details),'[]'::jsonb),
 'review','All policies shown; a missing bucket reference does not prove no effect on vendor-quotes.') details
 union all select 2,'storage_policy_functions',jsonb_build_object('functions',coalesce((select jsonb_agg(item order by polname,nspname,proname) from function_details),'[]'::jsonb),
 'review','Catalog dependencies are not a complete call graph; inspect dynamic and transitive calls manually.')
 union all select 3,'owner_report_schema',jsonb_build_object('tables',coalesce((select jsonb_agg(item order by table_name) from schema_details),'[]'::jsonb))
 union all select 4,'owner_report_constraints',jsonb_build_object('constraints',coalesce((select jsonb_agg(item order by table_name,conname) from constraint_details),'[]'::jsonb),
 'classification','Reference review; these existing constraints are not all migration prerequisites.')
 union all select 5,'migration_fk_dependency_matrix',jsonb_build_object('dependencies',coalesce((select jsonb_agg(item order by constraint_name) from fk_details),'[]'::jsonb),
 'note','Existing owner report relationships are reference review in owner_report_constraints; only migration-created FKs are mandatory here.')
 union all select 6,'manual_review_summary',jsonb_build_object('automated_preflight_ready',s.automated_preflight_ready,
 'owner_report_dependency_ready',s.owner_report_dependency_ready,'storage_policy_manual_review_required',true,
 'unresolved_items',jsonb_build_array('Review all applicable policy expressions, role membership, restrictive policy interactions and referenced/transitive functions.',
 'Compare owner report constraints and repair/organization relationships with the existing production design.',
 'No automatic migration approval; parent key and type checks do not prove all migration prerequisites.')) from summary s
)
select section,details from results order by ord;

// Isolated in-memory PostgreSQL only. No env files, network, or production connections.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { pathToFileURL } from 'node:url';
import { randomUUID } from 'node:crypto';
const { PGlite } = await import(pathToFileURL(join(tmpdir(),'vendor-quote-request-phase1-sql-test/node_modules/@electric-sql/pglite/dist/index.js')).href);
const db=new PGlite();
const org=randomUUID(),other=randomUUID(),actor=randomUUID(),vendor=randomUUID(),dispatch=randomUUID(),tenantDispatch=randomUUID();
let checks=0;
const check=(value,message)=>{assert.ok(value,message);checks++;};
const one=async(sql,params=[])=> (await db.query(sql,params)).rows[0];
const deny=async(sql,params=[])=>{await assert.rejects(db.query(sql,params));checks++;};
try {
  await db.exec(`create role anon;create role authenticated;create role service_role bypassrls;
    create schema auth;create schema private;create schema storage;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
    create function private.has_org_role(uuid,text[]) returns boolean language sql as $$select true$$;
    create table organizations(id uuid primary key,name text not null);
    create table organization_members(organization_id uuid,auth_user_id uuid,is_active boolean,role text,primary key(organization_id,auth_user_id));
    create table repair_requests(id bigint primary key,organization_id uuid not null,property_name text,room_number text,location_type text,category text,source_type text,tenant_account_id uuid,unique(organization_id,id));
    create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
    create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text,metadata jsonb,user_metadata jsonb,is_delete_marker boolean default false,archived_at timestamptz);
    alter table storage.objects enable row level security;
    insert into storage.buckets values('vendor-quotes','vendor-quotes',false,15728640,array['application/pdf']),('owner-estimates','owner-estimates',false,15728640,array['application/pdf','image/jpeg','image/png']);
    create table owner_reports(id uuid primary key,organization_id uuid not null,repair_request_id bigint,estimated_amount bigint,unique(organization_id,id));
    create table owner_report_estimate_files(id uuid primary key,organization_id uuid not null,repair_request_id bigint,owner_report_id uuid,storage_path text,original_filename text,mime_type text,file_size bigint,sort_order integer,uploaded_by uuid,deleted_at timestamptz);`);
  await db.exec(readFileSync(new URL('../vendor-dispatch-phase1.migration.sql',import.meta.url),'utf8'));
  await db.query('insert into organizations values($1,$2),($3,$4)',[org,'CREDO',other,'Other']);
  await db.query('insert into organization_members values($1,$2,true,$3)',[org,actor,'staff']);
  await db.query('insert into repair_requests(id,organization_id,source_type,tenant_account_id) values(27,$1,$2,null),(28,$1,$3,$4)',[org,'owner','tenant',randomUUID()]);
  await db.query('insert into repair_vendors(id,organization_id,company_name,contact_name) values($1,$2,$3,$4)',[vendor,org,'Fixture vendor','Contact']);
  await db.query("insert into repair_vendor_dispatches(id,organization_id,repair_request_id,vendor_id,assigned_by,request_id,instructions,status) values($1,$2,27,$3,$4,$5,'Shared scope','candidate'),($6,$2,28,$3,$4,$7,'Tenant shared scope','candidate')",[dispatch,org,vendor,actor,randomUUID(),tenantDispatch,randomUUID()]);
  await db.query("select set_config('request.jwt.claim.sub',$1,false)",[actor]);
  for(const d of [dispatch,tenantDispatch])await db.query("select transition_repair_vendor_dispatch($1,$2,'dispatched',$3,null)",[org,d,randomUUID()]);
  const preflight=readFileSync(new URL('../vendor-quote-request-phase1.production-preflight.readonly.sql',import.meta.url),'utf8');
  const runPreflight=async()=> { const result=await db.query(preflight); check(result.rows.length===8,'preflight returns eight rows'); return result.rows; };
  await db.exec('begin read only');
  const normal=await runPreflight();
  await db.exec('rollback');
  check(normal.slice(0,7).every(r=>r.all_match)&&normal[7].overall_ready&&normal[7].failed_sections.length===0,'preflight normal: '+JSON.stringify(normal));
  const constraintName=async(table,kind,columns)=> {
    const row=await one(`select quote_ident(c.conname) name from pg_constraint c where c.conrelid=to_regclass($1) and c.contype=$2 and
      (select array_agg(a.attname::text order by x.ord) from unnest(c.conkey) with ordinality x(attnum,ord)
       join pg_attribute a on a.attrelid=c.conrelid and a.attnum=x.attnum)=$3::text[]`,['public.'+table,kind,columns]);
    assert.ok(row,'fixture constraint exists: '+table+' '+columns);
    return row.name;
  };
  const lineFk=await constraintName('vendor_quote_lines','f',['organization_id','quote_version_id']);
  const fileFk=await constraintName('vendor_quote_files','f',['organization_id','quote_version_id']);
  const revisionKey=await constraintName('vendor_quote_versions','u',['organization_id','dispatch_id','revision_no']);
  const reportPk=await constraintName('owner_reports','p',['id']);
  const cases=[
    ['A','drop table public.vendor_quote_lines cascade','required_schema'],
    ['B','alter table public.owner_reports alter column estimated_amount type text','required_schema'],
    ['B numeric','alter table public.owner_reports alter column estimated_amount type numeric(12,2)','required_schema'],
    ['C','create table public.vendor_quote_requests(id uuid)','planned_object_collisions'],
    ['D','create function public.issue_vendor_quote_request() returns integer language sql as $$select 1$$','planned_object_collisions'],
    ['E index','create index owner_estimate_vendor_quote_once on public.owner_reports(id)','planned_object_collisions'],
    ['E constraint','alter table public.owner_reports add constraint owner_estimate_vendor_quote_fk check (true)','planned_object_collisions'],
    ['F','alter table public.repair_requests drop constraint repair_requests_organization_id_id_key cascade','organization_keys_and_fk_prerequisites'],
    ['G',"update storage.buckets set public=true where id='vendor-quotes'",'storage_and_acl_prerequisites'],
    ['H','alter table public.owner_reports drop column estimated_amount cascade','owner_report_compatibility'],
    ['I true','create policy unsafe on storage.objects for all to authenticated using (true) with check (true)','storage_and_acl_prerequisites'],
    ['I bucket',"create policy unsafe on storage.objects for select to authenticated using (bucket_id='vendor-quotes')",'storage_and_acl_prerequisites'],
    ['J','alter table public.vendor_quote_lines drop constraint '+lineFk,'existing_vendor_quote_contract'],
    ['K','alter table public.vendor_quote_files drop constraint '+fileFk,'existing_vendor_quote_contract'],
    ['L','alter table public.vendor_quote_versions drop constraint '+revisionKey,'existing_vendor_quote_contract'],
    ['M','alter table public.owner_reports drop constraint '+reportPk+' cascade','owner_report_compatibility'],
    ['storage missing','drop schema storage cascade','storage_and_acl_prerequisites']
  ];
  for(const [label,mutation,section] of cases) {
    await db.exec('begin');
    try {
      await db.exec(mutation);
      const rows=await runPreflight();
      check(rows.find(r=>r.section===section)?.all_match===false&&!rows[7].overall_ready&&rows[7].failed_sections.includes(section),'preflight '+label+': '+JSON.stringify(rows));
      console.log('Preflight '+label+': passed');
    } finally { await db.exec('rollback'); }
  }
  await db.exec('begin');
  try {
    await db.exec("create policy scoped on storage.objects for select to authenticated using (bucket_id='vendor-quotes' and name=auth.uid()::text)");
    const scoped=await runPreflight();
    check(scoped[7].overall_ready,'scoped policy remains allowed');
    console.log('Preflight scoped policy: passed');
  } finally { await db.exec('rollback'); }
  console.log('Preflight normal: 8 rows, 7/7 passed, overall ready.');
  await db.exec(readFileSync(new URL('../vendor-quote-request-phase1.migration.sql',import.meta.url),'utf8'));
  const issue=async(d=dispatch,repair=27,id=randomUUID(),hash=randomUUID().replaceAll('-','').repeat(2))=> (await one('select (public.issue_vendor_quote_request($1,$2,$3,$4,$5,$6)).*',[org,repair,d,actor,id,hash]));
  const request=await issue();
  check(request.status==='pending','A issued');
  check(request.token_hash.length===64 && !('token' in request),'B hash only');
  check((await one('select (inspect_vendor_quote_request($1,false)).*',[request.token_hash])).id===request.id,'C valid request');
  await deny('select inspect_vendor_quote_request($1,false)',['0'.repeat(64)]);
  await deny('select issue_vendor_quote_request($1,27,$2,$3,$4,$5)',[other,dispatch,actor,randomUUID(),'1'.repeat(64)]);
  const duplicate=await issue(dispatch,27,request.id,'2'.repeat(64));
  check(duplicate.id===request.id&&duplicate.token_hash===request.token_hash,'issuance retry idempotent');
  const second=await issue();
  await deny('select inspect_vendor_quote_request($1,false)',[request.token_hash]);
  await db.query('select revoke_vendor_quote_request($1,$2,$3,$4)',[org,dispatch,actor,second.id]);
  await deny('select inspect_vendor_quote_request($1,false)',[second.token_hash]);
  const expired=await issue();
  await db.query("update vendor_quote_requests set created_at=clock_timestamp()-interval '8 days',expires_at=clock_timestamp()-interval '1 day' where id=$1",[expired.id]);
  await deny('select inspect_vendor_quote_request($1,false)',[expired.token_hash]);
  const current=await issue();
  const sha='a'.repeat(64),operation=randomUUID();
  const reserve=await one('select (prepare_requested_vendor_quote($1,$2,$3,$4,$5)).*',[current.token_hash,operation,'quote.pdf',15,Buffer.from(sha,'hex')]);
  const secondOperation=randomUUID();
  const secondReserve=await one('select (prepare_requested_vendor_quote($1,$2,$3,$4,$5)).*',[current.token_hash,secondOperation,'quote2.pdf',15,Buffer.from(sha,'hex')]);
  check(reserve.repair_request_id===27,'O owner repair accepted');
  await deny('select prepare_requested_vendor_quote($1,$2,$3,$4,$5)',[current.token_hash,randomUUID(),'bad.txt',15,Buffer.from(sha,'hex')]);
  await deny('select prepare_requested_vendor_quote($1,$2,$3,$4,$5)',[current.token_hash,randomUUID(),'big.pdf',15728641,Buffer.from(sha,'hex')]);
  const path=`${org}/27/${dispatch}/${reserve.quote_id}/${reserve.file_id}.pdf`;
  await db.query("insert into storage.objects(bucket_id,name,metadata,user_metadata) values('vendor-quotes',$1,$2,$3)",[path,JSON.stringify({mimetype:'application/pdf',size:15}),JSON.stringify({sha256:sha})]);
  const lines=[{description:'Repair',quantity:2,unit:'式',unit_price_ex_tax:10000,line_amount_ex_tax:20000,tax_rate:0.1}];
  const submitParams=[current.token_hash,reserve.quote_id,reserve.file_id,operation,reserve.issued_at,reserve.received_at,null,'V27',JSON.stringify(lines),'quote.pdf',15,Buffer.from(sha,'hex'),'Note'];
  const submitSql='select (submit_requested_vendor_quote($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)).*';
  const quote=await one(submitSql,submitParams);
  await deny(submitSql,[current.token_hash,secondReserve.quote_id,secondReserve.file_id,secondOperation,secondReserve.issued_at,secondReserve.received_at,null,'V27',JSON.stringify(lines),'quote2.pdf',15,Buffer.from(sha,'hex'),'Note']);
  check(Number(quote.amount_inc_tax)===22000,'calculated amount');
  check((await one('select count(*) n from vendor_quote_lines where quote_version_id=$1',[quote.id])).n===1,'K lines');
  check((await one("select count(*) n from repair_vendor_dispatch_events where event_type='quote_received' and quote_version_id=$1",[quote.id])).n===1,'N event');
  check((await one(submitSql,submitParams)).id===quote.id,'L identical retry');
  await deny(submitSql,[...submitParams.slice(0,7),'Changed',...submitParams.slice(8)]);
  check((await one('select count(*) n from vendor_quote_versions where dispatch_id=$1',[dispatch])).n===1,'no duplicate revision');
  await deny('select prepare_requested_vendor_quote($1,$2,$3,$4,$5)',[current.token_hash,randomUUID(),'quote.pdf',15,Buffer.from(sha,'hex')]);
  const tenant=await issue(tenantDispatch,28);
  const tenantReservation=await one('select (prepare_requested_vendor_quote($1,$2,$3,$4,$5)).*',[tenant.token_hash,randomUUID(),'tenant.pdf',15,Buffer.from(sha,'hex')]);
  check(tenantReservation.repair_request_id===28,'P tenant accepted');
  // A cancelled dispatch, inactive vendor/member, or tampered relationship cannot use the bearer.
  await db.query("select transition_repair_vendor_dispatch($1,$2,'cancelled',$3,null)",[org,tenantDispatch,randomUUID()]);
  await deny('select inspect_vendor_quote_request($1,false)',[tenant.token_hash]);
  const report=randomUUID(),ownerFile=randomUUID(),ownerPath=`${org}/27/${report}/${ownerFile}.pdf`;
  await db.query('insert into owner_reports(id,organization_id,repair_request_id) values($1,$2,27)',[report,org]);
  check((await one('select count(*) n from owner_report_estimate_files')).n===0,'R no automatic disclosure');
  await db.query("insert into storage.objects(bucket_id,name,metadata) values('owner-estimates',$1,$2)",[ownerPath,JSON.stringify({mimetype:'application/pdf',size:15})]);
  const pub=[org,27,report,quote.id,actor,30000,ownerFile,ownerPath,'quote.pdf',15,true];
  const pubSql='select publish_vendor_quote_to_owner($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)';
  await deny(pubSql,[...pub.slice(0,10),false]);
  await deny(pubSql,[...pub.slice(0,5),'30000.5',...pub.slice(6)]);
  const published=await one(pubSql,pub);
  check(published.publish_vendor_quote_to_owner===ownerFile,'owner transfer initial id');
  check((await one(pubSql,pub)).publish_vendor_quote_to_owner===ownerFile,'owner transfer identical retry id');
  await assert.rejects(db.query(pubSql,[...pub.slice(0,5),30001,...pub.slice(6)]),/OWNER_DISCLOSURE_CONFLICT/);checks++;
  await assert.rejects(db.query(pubSql,[...pub.slice(0,8),'other.pdf',...pub.slice(9)]),/OWNER_DISCLOSURE_CONFLICT/);checks++;
  check((await one('select count(*) n from owner_report_estimate_files')).n===1,'Q explicit disclosure idempotent');
  check(Number((await one('select estimated_amount from owner_reports where id=$1',[report])).estimated_amount)===30000,'owner amount differs from cost');
  await deny("insert into owner_report_estimate_files(id,organization_id,owner_report_id,source_vendor_quote_id) values($1,$2,$3,$4)",[randomUUID(),org,report,quote.id]);
  await db.query('update owner_report_estimate_files set deleted_at=now() where id=$1',[ownerFile]);
  const replacement=randomUUID(),replacementPath=`${org}/27/${report}/${replacement}.pdf`;
  await db.query("insert into storage.objects(bucket_id,name,metadata) values('owner-estimates',$1,$2)",[replacementPath,JSON.stringify({mimetype:'application/pdf',size:15})]);
  check((await one(pubSql,[...pub.slice(0,6),replacement,replacementPath,...pub.slice(8)])).publish_vendor_quote_to_owner===replacement,'soft deleted source can be republished');
  check((await one('select count(*) n from owner_report_estimate_files where source_vendor_quote_id=$1',[quote.id])).n===2,'deleted history preserved');
  const fresh=await issue();
  await db.query('update organization_members set is_active=false where organization_id=$1 and auth_user_id=$2',[org,actor]);
  await deny('select inspect_vendor_quote_request($1,false)',[fresh.token_hash]);
  await db.query('update organization_members set is_active=true where organization_id=$1 and auth_user_id=$2',[org,actor]);
  await db.query('update repair_vendors set is_active=false where id=$1',[vendor]);
  await deny('select inspect_vendor_quote_request($1,false)',[fresh.token_hash]);
  await db.query('update repair_vendors set is_active=true where id=$1',[vendor]);
  const acls=await db.query("select p.oid::regprocedure::text signature,has_function_privilege('anon',p.oid,'EXECUTE') a,has_function_privilege('authenticated',p.oid,'EXECUTE') u,has_function_privilege('service_role',p.oid,'EXECUTE') s from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in ('issue_vendor_quote_request','revoke_vendor_quote_request','inspect_vendor_quote_request','prepare_requested_vendor_quote','submit_requested_vendor_quote','publish_vendor_quote_to_owner')");
  check(acls.rows.length===6&&acls.rows.every(r=>!r.a&&!r.u&&r.s),'service-only RPC ACL');
  const tableAcl=await one("select has_table_privilege('anon','vendor_quote_requests','SELECT') a,has_table_privilege('authenticated','vendor_quote_requests','SELECT') u,has_table_privilege('service_role','vendor_quote_requests','INSERT') i,has_table_privilege('service_role','vendor_quote_requests','UPDATE') w");
  check(!tableAcl.a&&!tableAcl.u&&!tableAcl.i&&!tableAcl.w,'request table inaccessible to browsers and service writes restricted to RPC');
  const postcheck=readFileSync(new URL('../vendor-quote-request-phase1.production-postcheck.readonly.sql',import.meta.url),'utf8');
  const post=async()=> (await db.query(postcheck)).rows;
  await db.exec('begin read only');
  const postNormal=await post();
  await db.exec('rollback');
  check(postNormal.length===11&&postNormal[10].overall_ready,'postcheck normal: '+JSON.stringify(postNormal));
  for(const [label,mutation,section] of [
    ['J','alter table vendor_quote_requests drop constraint vendor_quote_requests_pkey cascade','constraints'],
    ['K','drop function public.revoke_vendor_quote_request(uuid,uuid,uuid,uuid)','functions'],
    ['L','grant select on public.vendor_quote_requests to anon','acl'],
    ['M','drop index public.owner_estimate_vendor_quote_once','indexes']
  ]) {
    await db.exec('begin');
    try {
      await db.exec(mutation);
      const rows=await post();
      check(rows.length===11&&!rows[10].overall_ready&&rows.find(r=>r.section===section)?.all_match===false,'postcheck '+label+': '+JSON.stringify(rows));
      console.log('Postcheck '+label+': passed');
    } finally { await db.exec('rollback'); }
  }
  console.log(`Vendor quote request SQL: ${checks} checks passed (isolated PGlite).`);
}catch(error){console.error('Isolated SQL fixture failed:',error.message,error.where??'');process.exitCode=1;}
finally{await db.close();}

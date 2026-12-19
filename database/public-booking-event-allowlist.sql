-- STAGED RELEASE SQL — apply only after preview approval; no data/table/grant changes.
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $guard$ BEGIN
 IF md5(pg_get_functiondef('public.pitch_public_event(text,text,text,integer,text,text,text,text,text,text,jsonb)'::regprocedure)) NOT IN ('7073dc6cf1a99f4335ec3ada5fa64e49','2c1780869c2b994479516bb7e2a9d06b') THEN
  RAISE EXCEPTION 'Unexpected live analytics function definition; stop and re-review';
 END IF;
END $guard$;
CREATE OR REPLACE FUNCTION public.pitch_public_event(p_event_type text DEFAULT NULL::text, p_venue text DEFAULT NULL::text, p_date_key text DEFAULT NULL::text, p_hour integer DEFAULT NULL::integer, p_sponsor_code text DEFAULT NULL::text, p_visit_id text DEFAULT NULL::text, p_referrer text DEFAULT NULL::text, p_utm_source text DEFAULT NULL::text, p_utm_medium text DEFAULT NULL::text, p_utm_campaign text DEFAULT NULL::text, p_meta jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_catalog'
AS $function$
declare v_date date; v_key text;
begin
 if p_event_type not in ('page_view','venue_view','date_view','sponsor_impression','sponsor_click','slot_selected','booking_started','booking_submitted','booking_error','slot_lost','unavailable_interest','unavailable_slot_selected','booking_submit_attempt','booking_result_unknown','page_ready','page_load_failed','availability_loaded','availability_error','whatsapp_click','share_clicked','booking_validation_error','alternative_search','alternative_selected','booking_duplicate_guard') then return; end if;
 if not private.public_rate_limit('event_visit',120,3600,
   encode(extensions.digest(coalesce(nullif(p_visit_id,''),private.public_request_subject()),'sha256'),'hex')) then return; end if;
 if nullif(trim(p_date_key),'') is not null then
   begin
     if p_date_key ~ '^\d{4}-\d{2}-\d{2}$' then v_date:=p_date_key::date;
     else v_date:=private.app_date_key_to_date(p_date_key); end if;
     v_key:=private.app_date_to_key(v_date);
   exception when others then v_key:=null; end;
 end if;
 insert into public.public_booking_events(event_type,venue,date_key,hour,sponsor_code,visit_id,referrer,utm_source,utm_medium,utm_campaign,meta)
 values(p_event_type,left(p_venue,80),v_key,p_hour,left(p_sponsor_code,80),left(p_visit_id,80),left(p_referrer,500),left(p_utm_source,100),left(p_utm_medium,100),left(p_utm_campaign,150),coalesce(p_meta,'{}'::jsonb));
end $function$
;
COMMIT;

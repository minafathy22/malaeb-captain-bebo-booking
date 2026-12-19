-- Synthetic minimal schema, no live data, no credentials, no hosted DB.
CREATE SCHEMA private;
CREATE SCHEMA extensions;
CREATE EXTENSION pgcrypto WITH SCHEMA extensions;
CREATE TABLE public.venues(id text PRIMARY KEY, active boolean, public_booking_enabled boolean);
CREATE TABLE public.settings(id text PRIMARY KEY,eve_start int,eve_end int,day_rate numeric,eve_rate numeric);
CREATE TABLE public.bookings(id text PRIMARY KEY,venue text,deleted_at timestamptz);
CREATE TABLE public.repeat_rules(id text PRIMARY KEY,venue text,deleted_at timestamptz,weekday int,start_date date,until date,hour int,span int);
CREATE TABLE public.repeat_exceptions_calendar_v(rule_id text,calendar_date date);
CREATE TABLE public.venue_closures(venue text,active boolean,start_at timestamptz,end_at timestamptz);
CREATE TABLE public.customers(phone text,business_key text,blocked boolean);
CREATE TABLE public.booking_requests(id text PRIMARY KEY,date_key text,hour int,name text,phone text,details text,status text,venue text,span int,quoted_price numeric,source text,expires_at timestamptz,sponsor_code text,group_id text);
CREATE TABLE public.public_booking_events(event_type text,venue text,date_key text,hour int,sponsor_code text,visit_id text,referrer text,utm_source text,utm_medium text,utm_campaign text,meta jsonb);
CREATE FUNCTION private.app_date_to_key(date) RETURNS text LANGUAGE SQL IMMUTABLE AS $$ SELECT extract(year from $1)::int||'-'||(extract(month from $1)::int-1)||'-'||extract(day from $1)::int $$;
CREATE FUNCTION private.app_date_key_to_date(text) RETURNS date LANGUAGE SQL IMMUTABLE AS $$ SELECT make_date(split_part($1,'-',1)::int,split_part($1,'-',2)::int+1,split_part($1,'-',3)::int) $$;
CREATE FUNCTION private.public_booking_work_hours(text,date) RETURNS jsonb LANGUAGE SQL AS $$ SELECT '{"open":0,"close":24}'::jsonb $$;
CREATE FUNCTION private.public_rate_limit(text,int,int,text) RETURNS boolean LANGUAGE SQL AS $$ SELECT true $$;
CREATE FUNCTION private.public_request_subject() RETURNS text LANGUAGE SQL AS $$ SELECT 'synthetic'::text $$;
CREATE FUNCTION private.venue_business(text) RETURNS text LANGUAGE SQL AS $$ SELECT CASE WHEN $1='church_fixture' THEN 'church_fixture' ELSE 'captain_bebo' END $$;
CREATE FUNCTION private.request_slot_overlap(text,date,int,text) RETURNS boolean LANGUAGE SQL AS $$
 SELECT EXISTS (SELECT 1 FROM public.booking_requests r WHERE r.venue=$1 AND r.status='pending' AND r.expires_at>now() AND ($4 IS NULL OR r.id<>$4)
 AND ($2::timestamp+make_interval(hours=>$3)) >= (private.app_date_key_to_date(r.date_key)::timestamp+make_interval(hours=>r.hour))
 AND ($2::timestamp+make_interval(hours=>$3)) < (private.app_date_key_to_date(r.date_key)::timestamp+make_interval(hours=>r.hour+r.span)));
$$;
INSERT INTO public.venues VALUES ('rey',true,true),('shobra_big',true,true),('shobra_small',true,true),('church_fixture',true,false);
INSERT INTO public.settings VALUES ('pricing',18,6,300,350);

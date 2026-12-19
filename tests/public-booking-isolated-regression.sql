-- Run only after the staged migrations on isolated fixture data.
DO $$
DECLARE d date := (now() AT TIME ZONE 'Africa/Cairo')::date; a jsonb; b jsonb; t int; e text; n int;
BEGIN
 -- Actual generated definition hashes must be identical to guarded targets.
 IF md5(pg_get_functiondef('public.pitch_public_availability(text,date)'::regprocedure)) <> 'ffe3caa31e1702dc88e1a8d8668baab4'
 OR md5(pg_get_functiondef('public.pitch_public_submit_booking(text,date,integer,integer,text,text,text,text)'::regprocedure)) <> '465a269bda39f6f2a12e678618d91a06'
 OR md5(pg_get_functiondef('public.pitch_public_event(text,text,text,integer,text,text,text,text,text,text,jsonb)'::regprocedure)) <> '7ed6c0e40a5a72fc2171b34feb71d7a5' THEN RAISE EXCEPTION 'New function hashes differ'; END IF;
 RAISE NOTICE 'PASS target function hashes';
 -- Closure from 23:30 until 01:00; 23 and 00 blocked, adjacent 22 and 01 free.
 INSERT INTO public.venue_closures VALUES ('rey',true,((d+1)::timestamp+interval '23 hours 30 minutes') AT TIME ZONE 'Africa/Cairo',((d+2)::timestamp+interval '1 hour') AT TIME ZONE 'Africa/Cairo');
 a:=public.pitch_public_availability('rey',d+1); b:=public.pitch_public_availability('rey',d+2);
 IF (a->'slots'->23->>'available')::bool OR (b->'slots'->0->>'available')::bool
 OR NOT (a->'slots'->22->>'available')::bool OR NOT (b->'slots'->1->>'available')::bool THEN RAISE EXCEPTION 'Wrong closure boundaries'; END IF;
 RAISE NOTICE 'PASS overnight closure boundaries';
 -- A span cannot enter a closure, regardless of the selected initial slot.
 BEGIN PERFORM public.pitch_public_submit_booking('rey',d+1,22,2,'TEST','01000000000'); RAISE EXCEPTION 'Unexpected success'; EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'SLOT_TAKEN' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS span overlapping closure rejected';
 -- Adjacent unrelated venue and actual overnight price/date.
 a:=public.pitch_public_submit_booking('shobra_big',d+1,23,2,'TEST','01000000000');
 IF (a->>'price')::numeric<>700 OR (a->>'end_date')::date<>d+2 OR (a->>'end_hour')::int<>1 THEN RAISE EXCEPTION 'Wrong overnight price/date'; END IF;
 RAISE NOTICE 'PASS two-hour overnight request and isolation from other venue closure';
 BEGIN PERFORM public.pitch_public_submit_booking('shobra_big',d+2,0,1,'TEST','01000000000'); RAISE EXCEPTION 'Unexpected success'; EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'SLOT_TAKEN' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS pending overlap blocks second request';
 t:=extract(hour from now() AT TIME ZONE 'Africa/Cairo')::int;
 BEGIN PERFORM public.pitch_public_submit_booking('rey',d,t,1,'TEST','01000000000'); RAISE EXCEPTION 'Unexpected success'; EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'SLOT_TAKEN' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS current-hour request cannot be submitted';
 BEGIN PERFORM public.pitch_public_submit_booking('rey',d+14,23,2,'TEST','01000000000'); RAISE EXCEPTION 'Unexpected success'; EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'DATE_OUT_OF_RANGE' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS final-day horizon enforced across midnight';
 BEGIN PERFORM public.pitch_public_submit_booking('rey',d+1,NULL,1,'TEST','01000000000'); RAISE EXCEPTION 'Unexpected success'; EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'INVALID_DURATION' THEN RAISE; END IF; END;
 BEGIN PERFORM public.pitch_public_availability('rey',NULL); RAISE EXCEPTION 'Unexpected success'; EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'DATE_OUT_OF_RANGE' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS null date/hour rejected';
 BEGIN PERFORM public.pitch_public_availability('church_fixture',d+1); RAISE EXCEPTION 'Unexpected success'; EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'VENUE_NOT_FOUND' THEN RAISE; END IF; END;
 BEGIN PERFORM public.pitch_public_submit_booking('church_fixture',d+1,13,1,'TEST','01000000000'); RAISE EXCEPTION 'Unexpected success'; EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'VENUE_NOT_FOUND' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS non-public venue exclusion';
 FOREACH e IN ARRAY ARRAY['page_entry','page_view','page_ready','unavailable_slot_selected','booking_submit_attempt','booking_result_unknown','whatsapp_click','share_clicked'] LOOP
  PERFORM public.pitch_public_event(p_event_type=>e,p_venue=>CASE WHEN e='page_entry' THEN NULL ELSE 'rey' END,p_date_key=>d::text,p_visit_id=>'synthetic');
 END LOOP;
 PERFORM public.pitch_public_event(p_event_type=>'unknown_event',p_visit_id=>'synthetic');
 SELECT count(*) INTO n FROM public.public_booking_events WHERE visit_id='synthetic';
 IF n<>8 OR NOT EXISTS(SELECT 1 FROM public.public_booking_events WHERE event_type='page_view' AND venue='rey') OR NOT EXISTS(SELECT 1 FROM public.public_booking_events WHERE event_type='page_entry' AND venue IS NULL) THEN RAISE EXCEPTION 'New/legacy telemetry mismatch'; END IF;
 RAISE NOTICE 'PASS new/legacy analytics plus unknown-event rejection';
 IF (SELECT count(*) FROM public.booking_requests)<>1 THEN RAISE EXCEPTION 'Unexpected synthetic requests'; END IF;
END $$;

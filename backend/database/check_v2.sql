-- Disposable DB, migrations 000001 through 000005. Minimal fixtures test SQL constraints only.
BEGIN;
DO $$
DECLARE
    u uuid := gen_random_uuid();
    j uuid := gen_random_uuid();
    t uuid := gen_random_uuid();
    r uuid := gen_random_uuid();
    s uuid := gen_random_uuid();
    b uuid := gen_random_uuid();
    report uuid := gen_random_uuid();
    reg jsonb;
BEGIN
    INSERT INTO users(id,email,password_hash) VALUES (u, u::text || '@example.test','fixture');
    INSERT INTO jobs(id,user_id,audio_object_key,audio_format,audio_size_bytes,parameters,
                     request_operation,idempotency_key,request_hash)
    VALUES (j,u,'a.mp3','mp3',42,'{}','upload','same-key',repeat('a',64));
    BEGIN
        INSERT INTO jobs(user_id,audio_object_key,audio_format,audio_size_bytes,parameters,
                         request_operation,idempotency_key,request_hash)
        VALUES (u,'b.mp3','mp3',42,'{}','upload','same-key',repeat('b',64));
        RAISE EXCEPTION 'Duplicate HTTP operation accepted';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    UPDATE jobs SET status='queued' WHERE id=j;
    UPDATE jobs SET status='processing', progress=0, stage='preprocess' WHERE id=j;
    IF NOT EXISTS (SELECT 1 FROM jobs WHERE id=j AND started_at IS NOT NULL) THEN
        RAISE EXCEPTION 'Missing started_at';
    END IF;
    UPDATE jobs SET progress=42 WHERE id=j;
    BEGIN
        UPDATE jobs SET progress=1 WHERE id=j;
        RAISE EXCEPTION 'Regression accepted';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE jobs SET status='completed',progress=100 WHERE id=j;
        RAISE EXCEPTION 'Stale stage accepted';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    UPDATE jobs SET status='completed', stage=NULL, progress=100 WHERE id=j;
    BEGIN
        UPDATE jobs SET status='failed' WHERE id=j;
        RAISE EXCEPTION 'Late failure accepted';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    INSERT INTO tabs(id,job_id,current_revision_id,rhythm_ref) VALUES(t,j,r,'{}');
    INSERT INTO tab_revisions(revision_id,tab_id,content,validation_ref)
    VALUES (r,t,jsonb_build_object('contract_type','TabRevision','schema_version','1.0',
        'data',jsonb_build_object('revision_id',r,'validation_ref','{}'::jsonb,'rhythm_ref','{}'::jsonb)), '{}');
    IF NOT EXISTS (SELECT 1 FROM visible_tabs_v2 WHERE id=t) THEN
        RAISE EXCEPTION 'Accepted tab missing';
    END IF;
    reg := jsonb_build_object('contract_type','TrainingSession','data',
        jsonb_build_object('session_id',s,'tab_id',t,'revision_id',r,'finished_at',NULL));
    INSERT INTO training_sessions(id,user_id,tab_id,revision_id,schema_version,registration)
    VALUES(s,u,t,r,2,reg);
    INSERT INTO training_event_batches(session_id,batch_id,sequence_start,sequence_end,payload)
    VALUES(s,b,1,1,jsonb_build_object('batch_id',b,'sequence_start',1,'sequence_end',1,'events','[{}]'::jsonb));
    BEGIN
        INSERT INTO training_reports VALUES(report,s,1,jsonb_build_object('contract_type','TrainingReport',
            'data',jsonb_build_object('report_id',report,'session_id',s)));
        RAISE EXCEPTION 'Report accepted before finalize';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    UPDATE training_sessions SET final_snapshot=jsonb_set(reg,'{data,finished_at}',to_jsonb(now())),
        final_sequence_number=1 WHERE id=s;
    INSERT INTO training_reports VALUES(report,s,1,jsonb_build_object('contract_type','TrainingReport',
        'data',jsonb_build_object('report_id',report,'session_id',s)));
    SET CONSTRAINTS ALL IMMEDIATE;
END $$;
ROLLBACK;

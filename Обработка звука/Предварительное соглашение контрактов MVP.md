# Предварительное соглашение контрактов MVP

## 1. Назначение и обозначения

> Область документа — генерация табулатуры и её взаимодействие с Go, редактором, плеером и проверкой игры.

- Поле обязательно, если после имени нет `?`. В типе `T|null` null разрешён, но поле должно присутствовать.
- `UUID` — строка UUID; `UTC` — дата RFC 3339; `Hash` — SHA-256, 64 шестнадцатеричных символа; `Sec` — конечное число секунд.
- `Ref` — ArtifactRef из раздела 2. Ссылка ведёт на конкретный неизменяемый файл, а не на «последнюю версию».
- `EventRef` — `{document_id: UUID, event_id: UUID}`. По типу документа различаются наблюдение модели, нота записи и событие боя.
- `Beat` — сокращённая дробь `{num: int, den: int>0}` в четвертных долях. Восьмая — `{num:1,den:2}`.
- Таблицы документов описывают содержимое `data`. К сохраняемому документу добавляется общая оболочка Document<T\>.
- Карты вида `map<string,Ref>` имеют именованные ключи. Поля конкретной стадии не прячутся в произвольном общем JSON.

Согласованные структуры для Go и API закреплены в [JSON Schema MVP v2](../../backend/database/json_schemas/mvp-v2.schema.json) и [OpenAPI](../../openapi.yml). Набор backend v2 заменяет прежние плоские форматы; версия каждого Document остаётся строкой `1.0`. Целевое хранение и переход со старой БД описаны в [контрактах JSONB](../../backend/database/JSONB_Contracts.md); миграции хранения ещё предстоят.

## 2. Общие структуры

### 2.1. Document<T\> и происхождение

| Поле оболочки    | Тип        | Кто заполняет и для чего                                                    |
| ---------------- | ---------- | --------------------------------------------------------------------------- |
| `contract_type`  | string     | Производитель; например, `NoteObservationSet`, определяет схему data.  |
| `schema_version` | string     | Предлагаемая начальная версия `1.0`, независима для каждого типа документа. |
| `document_id`    | UUID       | Производитель; ID неизменяемого документа.                                  |
| `created_at`     | UTC        | Время создания.                                                             |
| `run_id`         | UUID\|null | Исполнитель анализа; null для документов вне анализа.                       |
| `provenance`     | Provenance | Происхождение данных.                                                       |
| `data`           | T          | Поля соответствующего контракта ниже.                                       |

Provenance содержит `producer:string`, `implementation_version:string`, `code_revision:string`, `config_sha256:Hash`, `input_refs:Ref[]`, `model_bundle_ref:Ref|null`. При ручном вводе/разметке producer равен manual/reference. Если конфигурация не применима, config_sha256 — хеш сохранённой пустой конфигурации. Первичный ввод имеет пустой input_refs. Поле contract_type совпадает с названием структуры: например, TabRevision, GenerationConfig, RhythmAnalysis или TrainingReport.

`document_id` обозначает документ, `artifact_id` — его физический артефакт. Экспорт или преобразование формата получает другой artifact_id. Изменённый документ получает новый document_id. ID не выводятся из номера элемента массива.

### 2.2. ArtifactRef и адрес файла

| Поле | Тип | Кто использует |
| --- | --- | --- |
| `artifact_id` | UUID | Реестр артефактов и все ссылки. |
| `document_id` | UUID\|null | ID JSON-документа; null для аудио/массива/экспорта. |
| `artifact_type` | string | Логический тип: source_audio, notes_raw, rhythm, musicxml и т. п. |
| `content_type` | string | Декодер: application/json, audio/wav и т. п. |
| `sha256` | Hash | Проверка содержимого и отпечаток входов стадии. |
| `size_bytes` | int&gt;=0 | Проверка полноты записи. |
| `contract_type` | string\|null | Тип Document для структурированных данных. |
| `schema_version` | string\|null | Версия его схемы, иначе null. |
| `storage` | StorageLocator | Адрес для адаптера хранения; не пользовательский URL. |

StorageLocator: `{backend:local|minio, space:audio|artifacts, object_key:string}`. В baseline файл лежит в `<artifact_root>/<space>/<object_key>`. В MVP space=audio соответствует приватному `largo-{env}-audio`, space=artifacts — `largo-{env}-artifacts`. Окружение задаёт адаптер, а модуль вызывает `store.read(ref)` без разбора bucket или пути.

ArtifactRef и публичный Artifact используют одни artifact_id, artifact_type и content_type. В PostgreSQL общий реестр artifacts хранит artifact_id как id и полный Ref; job_artifacts остаётся проекцией опубликованных файлов Job с тем же UUID. Storage.object_key соответствует object_key в обеих записях. Artifact_type обозначает вид артефакта, contract_type — схему содержимого JSON-документа. Поле kind у Confidence описывает смысл оценки уверенности и остаётся без изменения.

Ключ оригинала: `assets/{asset_id}/original.{ext}`. Ключ выходного файла стадии: `runs/{run_id}/stages/{stage_name}/{attempt_id}/{artifact_id}.{ext}`. Manifest: тот же префикс и `manifest.json`. Подписанные URL не сохраняются в Ref, документах и сообщениях очереди.

### 2.3. Общие вложенные типы

| Тип | Точные поля | Правило |
| --- | --- | --- |
| SourceSpan | `start_sec:Sec`, `end_sec:Sec` | От начала оригинала, полуоткрытый интервал [start,end), end&gt;start. |
| Confidence | `value:number`, `kind:raw_activation\|uncalibrated_score\|probability`, `calibration_ref:Ref\|null` | Для probability нужны калибровка и value в [0,1]. Если оценки нет, всё поле Confidence равно null. |
| Issue | `issue_id:UUID`, `code:string`, `severity:info\|warning\|error`, `message:string`, `event_refs:EventRef[]`, `source_span:SourceSpan\|null`, `blocks:string[]` | blocks перечисляет недоступные действия, например tab_export/evaluate_attack. |
| Property&lt;T&gt; | `state:known\|unknown\|not_applicable`, `value:T\|null`, `confidence:Confidence\|null` | При known значение задано, при других состояниях value=null. |
| Layer&lt;T&gt; | `availability:available\|not_run\|unsupported\|failed`, `coverage:SourceSpan[]`, `events:T[]\|null`, `issues:Issue[]` | При available events — массив, включая пустой; иначе null. |
| Instrument | `strings:{string_number:int,open_pitch_midi:int}[]`, `capo_fret:int>=0`, `max_fret:int>=0` | Струна 1 — самая тонкая, open_pitch_midi — высота без каподастра. |

Fret считается от каподастра. Звучащая высота = open_pitch_midi + capo_fret + fret. Max_fret — последний физический лад инструмента; проверяется capo_fret + fret <= max_fret. Экспортёр переводит соглашение во внешний формат. В API используется тот же Instrument внутри Tab.content.data.instrument; отдельной копии tuning нет. Текстовое open_note вычисляется для отображения. Unknown не подменяется false или нулём. Пустой доступный слой означает отсутствие найденных событий только в указанном покрытии. Not_run не доказывает отсутствие звука.

## 3. Где сохраняются данные

| Данные | Baseline | MVP | Кто пишет / читает |
| --- | --- | --- | --- |
| Оригинал MP3/WAV | `audio/assets/{asset_id}/original.{ext}` | Аналогичный key в MinIO audio | Импортёр / Go пишет; preprocess читает. |
| AudioAsset исходника | `artifacts/assets/{asset_id}/asset.json` | MinIO artifacts; Go индексирует asset_id и владельца | Импортёр / Go; читают аудиостадии. |
| GenerationConfig / GenerationRequest | `artifacts/runs/{run_id}/config.json` и `request.json` | MinIO artifacts, ссылки в analysis_runs | Импортёр / Go; читает менеджер. |
| Рабочие аудиокопии | Файлы стадии preprocess в artifacts | MinIO artifacts | Python пишет; модели читают через AudioAsset.file_ref. |
| Документы стадий | JSON по ключам из Ref | MinIO artifacts | Python пишет; следующие стадии читают по Ref. |
| Полные выходы моделей | NPZ плюс ModelOutput с описанием массивов | MinIO artifacts по политике диагностики | Модель пишет; декодер/оценщик читают. |
| Manifest стадии | manifest.json рядом с выходами | MinIO artifacts | Стадия пишет; реестр проверяет. |
| Состояние анализа | `<registry_root>/runs/{run_id}/run.json` | Таблица Go analysis_runs | Локальный реестр / только Go. |
| Принятые результаты стадий | `<registry_root>/runs/{run_id}/stages/{stage_name}.json` | analysis_stages и analysis_attempts | Локальный реестр / только Go. |
| Кандидат TabRevision | JSON стадии assemble | MinIO artifacts | Python пишет; Go принимает. |
| Tab и принятые редакции | Локальный просмотр читает JSON кандидата | tabs и tab_revisions, content JSONB — принятый снимок | Go пишет; браузер получает через Go. |
| Карта времени принятой табулатуры | Ref из TabRevision.rhythm_ref | tabs.rhythm_ref — ArtifactRef на Document<RhythmAnalysis> в MinIO artifacts; артефакт зарегистрирован в job_artifacts | Go сохраняет ссылку; API выдаёт её плееру и оценщику. |
| Экспорты и DisplayMapping | Файлы export в artifacts | MinIO artifacts, индексы артефактов у Go | Экспортёр пишет; плеер читает. |
| Правки (post-MVP) | JSON в локальном эксперименте при его наличии | Предлагаемая tab_edit_operations | Go принимает, Python читает принятый набор. |
| События тренировки | IndexedDB до подтверждения сервера | Предлагаемая training_event_batches | Браузер создаёт; Go валидирует и сохраняет. |
| Итоги тренировки | Локальная копия сессии | training_sessions и предлагаемая training_reports | Go сохраняет проверенные результаты. |

Для запуска генератора, реестра файлов и ревизий подготовлена миграция 000003; она не применялась к БД. Хранение событий и отчётов тренировки требует отдельной миграции. TabRevision остаётся неизменяемым снимком результата MVP; tab_edit_operations, история ручных правок и указатели черновой/опубликованной версии потребуются с редактором после MVP. Их минимальные поля:

| Таблица | Поля |
| --- | --- |
| analysis_runs | run_id, job_id, asset_id, request_ref, config_ref, graph_version, state, result_manifest_ref, created_at, updated_at. |
| analysis_stages | run_id, stage_name, current_attempt_id; одна строка стадии в запуске. |
| analysis_attempts | attempt_id, run_id, stage_name, input_fingerprint, state, result_ref, manifest_ref, decision, reason_code, accepted_at; история попыток. |
| artifacts | id, ref, owner_user_id, retention_class, created_at; единый реестр файлов. |
| artifact_links | artifact_id, owner_type, owner_id; ссылки от запусков, попыток, ревизий, сессий, экспериментов и комплектов моделей. |
| tab_revisions | revision_id, tab_id, parent_revision_id, analysis_run_id, content, validation_ref, created_at. |
| tab_edit_operations | operation_id, tab_id, base_revision_id, batch_id, type, payload, intent, protect_fields, author_user_id, created_at. |
| training_event_batches | session_id, batch_id, sequence_start, sequence_end, payload, payload_hash, created_at; дедупликация отдельных событий/номеров обеспечивается Go и индексом их идентичности. |
| training_reports | report_id, session_id, revision_id, parent_report_id, origin, content, created_at. |

Поля записей состояния имеют следующие типы: все ID — UUID, ссылки — Ref в JSONB, input_fingerprint — Hash, даты — UTC, graph_version/stage_name — string. AnalysisRun.state принимает pending/running/completed/failed; AnalysisAttempt.state — pending/running/proposed/accepted/rejected/failed; analysis_stages хранит указатель текущей попытки. Это вычислительные состояния, а не расширение публичной машины состояний Job. Для непринятого результата manifest_ref/accepted_at могут быть null. AnalysisRun содержит явный result_manifest_ref=null до завершения.

После MVP в tabs добавляются указатели текущей черновой и опубликованной редакции. Исходные и принятые файлы сохраняются, пока нужны связанным Job, редакциям и сессиям. Временные карты моделей имеют отдельную политику хранения. Сверка осиротевших объектов учитывает промежуточные стадии активного анализа; отсутствие строки итогового экспорта само по себе не разрешает удаление.

## 4. Как данные передаются между стадиями

1. Стадия получает StageRequest с именованными Ref, читает входы через ArtifactStore и проверяет схемы.
2. Вычисления работают с типизированными объектами. Классы Basic Pitch, Beat This!, music21 и AlphaTab не выходят за адаптеры.
3. Стадия записывает выходы под неизменяемыми ключами, затем manifest и StageResult.
4. Реестр принимает результат. В baseline — атомарная запись локального реестра, в MVP — проверка события и транзакция Go.
5. Исполнитель зависимой стадии получает Ref из принятого manifest. Перезапуск может прочитать их в другом процессе.

Локальный исполнитель может кэшировать прочитанные объекты в памяти. Но следующий запуск не зависит от памяти предыдущего процесса. Через RabbitMQ передаются только команды, метаданные и Ref, без аудио и NPZ.

### 4.1. GenerationRequest и конфигурация

ML поставляет версионируемые профили baseline_solo/mvp_solo для разработки и mvp_mix для пользователя. Go выбирает разрешённый профиль из поставленного каталога, закрепляет версии моделей, графа и инструмент, сохраняет полный снимок конфигурации, не подбирая параметры моделей. До транзакции Go сохраняет оригинал, AudioAsset, GenerationConfig и GenerationRequest в MinIO; ссылки и SHA-256 известны заранее. В одной транзакции создаются Job, AnalysisRun, записи реестра/ссылок и StartCommand в outbox. При ошибке транзакции файлы остаются непринятыми и позже очищаются. Для difficulty пока применяется единый профиль аппликатуры; ноты и музыка не упрощаются.

GenerationRequest.data:

| Поле | Тип | Кто использует |
| --- | --- | --- |
| `request_id` | UUID | Идемпотентность команды запуска. |
| `job_id` | UUID\|null | Серверная Job; baseline null. |
| `input_asset_ref` | Ref | Preprocess получает AudioAsset оригинала. |
| `config_ref` | Ref | Менеджер и стадии получают GenerationConfig. |
| `base_revision_ref` | Ref\|null | База при пересчёте. |
| `edits_ref` | Ref\|null | Принятые правки и защищённые поля. |

GenerationConfig.data:

| Поле | Тип | Кто использует |
| --- | --- | --- |
| `pipeline_profile` | string | Менеджер: mvp_mix для пользовательских запусков; baseline_solo / mvp_solo только для локальной разработки и экспериментов. |
| `graph_version` | string | Менеджер зависимостей. |
| `input_mode` | solo\|mix | Внутренняя настройка Python для выбора источников и графа. Для пользовательской Job всегда mix; solo доступен только при разработке и экспериментах. |
| `instrument` | Instrument | Диапазон нот, аппликатура, валидация, экспорт. |
| `stage_configs` | StageConfig[] | Собственные параметры стадий. |
| `required_outputs` | string[] | Условие успешного завершения: tab_revision/musicxml/display_mapping и т. п. |
| `limits` | `{max_duration_sec:Sec,max_file_bytes:int,stage_timeout_sec:map<string,Sec>}` | Импорт и исполнитель; значения из готового профиля. |

StageConfig: `stage_name:string`, `implementation:string`, `implementation_version:string`, `model_bundle_ref:Ref|null`, `parameters_contract:string`, `parameters:object`. Parameters имеет закрытую схему выбранного адаптера.

Пользовательский API не принимает выбор `input_mode` или произвольного `pipeline_profile`. Go формирует конфигурацию пользовательского запуска с `input_mode=mix` и профилем `mvp_mix`; локальная команда Python позволяет выбрать `solo` для известной отдельной гитары или готового стема. Автоматический классификатор `solo/mix` не нужен. Режим не меняет структуру музыкальных выходных документов.

| Стадия | Конкретные параметры baseline в parameters |
| --- | --- |
| preprocess | trim_silence=false, normalize_gain=false, correct_pitch=false. Профили рабочих копий объявляют адаптеры моделей. |
| transcribe | onset_threshold:number, frame_threshold:number, minimum_note_length_ms:number. |
| postprocess | postprocess_profile:string, enabled_rules:string[]. |
| rhythm | mode:auto/manual/reference, tempo_policy:variable/constant, meter_profile:4/4, dbn:false, anchors_ref:Ref\|null, interpretation_profile:string. |
| select | policy_version:auto_activity_v1, activity_threshold:number, primary_margin_sec:Sec; значения выбираются на dev. |
| quantize | allowed_steps:Beat[], policy_version:string, max_shift_sec:Sec. Baseline: четверти, восьмые, шестнадцатые. |
| fingering | strategy:first_valid/simple, beam_width:int&gt;0, lookahead_events:int&gt;=0, weights:{span:number,position_shift:number,string_change:number}. |
| export | display_format:musicxml/alphatex, midi_enabled:bool, exporter_version:string, alphatab_version:string. |

Пороговые значения подбираются на dev и сохраняются в профиле. Пользователь не подбирает их при каждом запуске. Другой адаптер имеет свой parameters_contract, но тот же выходной музыкальный контракт.

ModelBundle.data: `bundle_id:UUID`, `model_name:string`, `model_version:string`, `runtime:string`, `runtime_version:string`, `weights:{name:string,artifact_ref:Ref}[]`, `model_config_ref:Ref`, `input_audio_profile:{name:string,sample_rate_hz:int,channels:int}`, `adapter_version:string`, `license_record_ref:Ref`. Метаданные и закреплённые веса находятся в artifacts под `model-bundles/{bundle_id}/`; ModelRegistry проверяет хеши и предоставляет локальные копии адаптеру. Доступ к этому пространству выдаётся сервису, не произвольному пользовательскому запросу. До preprocess менеджер читает профили входа всех включённых моделей, чтобы подготовить нужные working_assets.

### 4.2. StageRequest, StageResult и Manifest

Вызов: `execute(request: StageRequest, context: StageContext) -> StageResult`.

| StageRequest: поле | Тип | Назначение |
| --- | --- | --- |
| `run_id`, `attempt_id` | UUID | Анализ и конкретная попытка. |
| `stage_name` | string | Имя из таблицы модулей в разделе 5. |
| `input_refs` | map&lt;string,Ref&gt; | Именованные входы строго по таблице модулей. |
| `config_ref` | Ref | Общая конфигурация; стадия читает собственные параметры. |
| `input_fingerprint` | Hash | Хеш входных файлов, конфигурации, реализации и применённых правок. |
| `base_revision_ref`, `edits_ref` | Ref\|null | Контекст защищённых изменений. |

StageContext не сериализуется: ArtifactStore, ModelRegistry, EventSink и ResultRegistry. ArtifactStore предоставляет read(ref), write_once(bytes,metadata), verify(ref). ResultRegistry — get_run(run_id), register_attempt(request), propose(result), get_decision(run_id,stage_name,attempt_id). Локальный адаптер реализует те же операции без HTTP.

| StageResult: поле | Тип | Назначение |
| --- | --- | --- |
| `run_id`, `attempt_id`, `stage_name`, `input_fingerprint` | Как в запросе | Реестр проверяет актуальность. |
| `state` | succeeded\|needs_review\|failed | Состояние вычисления; не публикация табулатуры. |
| `manifest_ref` | Ref\|null | Обязателен для succeeded/needs_review. |
| `issues` | Issue[] | Музыкальные и технические проблемы. |
| `error` | `{code:string,message:string,retryable:bool}\|null` | Задан при failed, иначе null. |
| `started_at`, `finished_at` | UTC | Время стадии. |

StageManifest.data: `run_id:UUID`, `stage_name:string`, `attempt_id:UUID`, `input_fingerprint:Hash`, `inputs:map<string,Ref>`, `outputs:map<string,Ref>`, `required_output_names:string[]`, `issues:Issue[]`. Имена outputs фиксирует таблица модулей. Manifest не ссылается сам на себя; StageResult записывается отдельным JSON и содержит manifest_ref.

Для ещё не включённых слоёв менеджер создаёт документ с availability=not_run. Это не успешное выполнение отсутствующей модели. При ошибке обязательной стадии зависимые вычисления не запускаются; промежуточные выходы доступны как частичный результат.

## 5. Матрица входов и выходов модулей

Имена слева от стрелки — точные ключи input_refs и outputs. Все выходы сохраняются в artifacts под префиксом стадии. В ячейках без названия типа используется тот же тип одноимённого входа из предыдущей строки.

Общие config_ref/base_revision_ref/edits_ref из StageRequest доступны всем стадиям и в таблице не повторяются. Если anchors_ref указан в конфигурации rhythm, менеджер переносит тот же Ref в input_refs.anchors; стадия проверяет их совпадение. Необязательные выходы raw_rhythm/raw_transcription/midi отсутствуют в outputs, если профиль их не сохраняет; обязательность определяет required_output_names.

| stage_name / модуль | Входы: ключ → документ | Выходы: ключ → документ | Следующие потребители |
| --- | --- | --- | --- |
| preprocess / предобработка | source → AudioAsset | prepared → PreparedAudio | sources, rhythm, transcribe, chords, strums. |
| sources / источники и разделение | prepared → PreparedAudio | sources → SourceAnalysis | transcribe, select, chords, strums, плеер. |
| rhythm / ритм | prepared; anchors → RhythmAnchors при наличии | rhythm → RhythmAnalysis; raw_rhythm → ModelOutput при сохранении | quantize, chords, strums, export, плеер, оценщик. |
| transcribe / транскрипция | prepared, sources | notes_raw → NoteObservationSet; raw_transcription → ModelOutput при сохранении | postprocess, оценщик. |
| postprocess / обработка нот | notes_raw; raw_transcription при необходимости | notes → NoteObservationSet; note_changes → NoteChangeSet | select, chords, strums, quantize, оценщик. |
| select / выбор партии | sources, notes | selection → GuitarPartSelection | chords, strums, quantize, редактор (post-MVP). |
| chords / аккорды | prepared, sources, rhythm, notes, selection | chords → ChordAnalysis | quantize, редактор (post-MVP), оценщик. |
| strums / бой | prepared, sources, rhythm, notes, selection | strums → StrumAnalysis | quantize, редактор (post-MVP), оценщик. |
| quantize / согласование и запись | notes, selection, rhythm, chords, strums; techniques/lyrics/arrangement при включении | score → ScoreDraft | fingering, assemble, редактор (post-MVP), оценщик. |
| fingering / аппликатура | score | fingering → FingeringResult | assemble, оценщик. |
| assemble / сборка и проверка | score, fingering, rhythm, selection | tab_revision → TabRevision; validation → ValidationReport | export, Go, редактор (post-MVP). |
| export / экспорт | tab_revision, validation, rhythm; source → AudioAsset | exports → ExportBundle; display_mapping → DisplayMapping; musicxml или alphatex, midi → файлы экспортов | Go, плеер, оценщик. |
| evaluate / эксперименты | dataset → DatasetRevision; protocol → EvaluationProtocol; ссылки на сравниваемые результаты | experiment → ExperimentReport | Разработчик; не меняет музыку. |

Ритм читает оригинал из PreparedAudio и не ждёт separator. В baseline sources описывает один известный вход, select выбирает его события, chords/strums имеют not_run. В MVP добавляются реализации, но ключи входов quantize не меняются.

## 6. Поля входных и выходных документов генератора

### 6.1. AudioAsset, PreparedAudio и ModelOutput

AudioAsset пишет импортёр для оригинала, preprocess/sources — для производных. Потребители — аудиоадаптеры и просмотрщик.

| Поле AudioAsset | Тип | Кто читает |
| --- | --- | --- |
| `asset_id` | UUID | Все ссылки на аудио. |
| `file_ref` | Ref | Адаптер чтения аудио. |
| `format` | string | Проверка фактического формата. |
| `sample_rate_hz` | int&gt;0 | Декодер и перевод отсчётов. |
| `sample_count` | int&gt;=0 | Длительность = sample_count/sample_rate_hz. |
| `channels` | int&gt;0 | Адаптер модели. |
| `source_asset_id` | UUID | Для оригинала равен asset_id; для копии — ID оригинала. |
| `time_transform` | TimeTransform | Перевод времени предсказаний в исходник. |
| `gain_multiplier` | number&gt;0 | Анализ динамики; baseline 1. |

TimeTransform: `mode:identity|piecewise_linear`, `points:{local_sec:Sec,source_sec:Sec}[]`, `valid_local_span:SourceSpan`. Для identity points пуст; время в секундах совпадает. Производная карта учитывает обрезку, задержки и изменение скорости при их наличии; порядок точек строго возрастает.

| Поле PreparedAudio | Тип | Кто читает |
| --- | --- | --- |
| `source_asset_ref` | Ref | Rhythm читает оригинал, остальные — происхождение. |
| `working_assets` | `{profile_name:string,asset_ref:Ref}[]` | Модель выбирает объявленный профиль частоты/каналов. |
| `quality` | `{peak_abs:number,clipped_sample_fraction:number,silent_spans:SourceSpan[],issues:Issue[]}` | UI и выбор допустимого анализа. |
| `operations` | `{name:string,parameters:object,output_asset_id:UUID}[]` | Воспроизводимость; parameters имеет схему операции. |

ModelOutput.data: `model_bundle_ref:Ref`, `audio_asset_ref:Ref`, `arrays:ArrayDescriptor[]`. ArrayDescriptor: `name:string`, `file_ref:Ref`, `dtype:string`, `shape:int[]`, `axes:string[]`, `frame_times_ref:Ref|null`, `frame_step_sec:Sec|null`, `time_origin_sec:Sec`, `value_semantics:string`.

Для временной оси задан либо явный массив frame_times в секундах рабочего аудио, либо регулярный шаг. Адаптер проверяет соответствие оригиналу через time_transform. Нельзя предполагать шаг карты только по размеру массива. Сами массивы находятся в NPZ, а описывающий JSON — рядом по отдельному Ref.

### 6.2. SourceAnalysis

Пишет sources; читают transcribe, select, chords, strums и плеер.

| Поле | Тип | Использование |
| --- | --- | --- |
| `source_asset_id` | UUID | Оригинальная запись. |
| `method` | declared_single_source\|separated\|direct_transcription | Происхождение кандидатов. |
| `stems` | `{stem_id:UUID,instrument_class:string,audio_asset_ref:Ref}[]` | Аудио моделей и микшера. |
| `parts` | SourcePart[] | Кандидаты исполнителей отдельно от классов стемов. |
| `issues` | Issue[] | В том числе невозможность различить две гитары. |

SourcePart: `source_part_id:UUID`, `instrument:Property<string>`, `stem_ids:UUID[]`, `activity:{span:SourceSpan,state:active|inactive|unknown,confidence:Confidence|null}[]`, `identity_confidence:Confidence|null`.

В baseline parts содержит одну известную гитару, method=declared_single_source. Activity может быть unknown: весь файл не объявляется доказанным непрерывным исполнением. Один guitar stem не считается автоматически одним гитаристом.

### 6.3. NoteObservationSet и NoteChangeSet

Пишут transcribe/postprocess; читают select, музыкальные слои, quantize и оценщик.

| Поле NoteObservationSet | Тип | Использование |
| --- | --- | --- |
| `source_asset_id` | UUID | Общая исходная шкала. |
| `source_analysis_ref` | Ref | Значение source_part_id. |
| `variant` | raw\|processed\|reference | Отличает модель, обработку и эталон. |
| `notes` | Layer&lt;NoteObservation&gt; | События и покрытие. |
| `model_output_ref` | Ref\|null | Декодирование и диагностика. |
| `parent_set_ref` | Ref\|null | Исходный набор до обработки. |

| Поле NoteObservation | Тип | Использование |
| --- | --- | --- |
| `observation_id` | UUID | Select и дальнейшие ссылки; не ID ноты AlphaTab. |
| `source_start_sec`, `source_end_sec` | Sec | Исходные атака и окончание, end&gt;start. |
| `pitch_midi` | int 0..127 | Квантование и допустимые позиции на грифе. |
| `pitch_offset_cents` | number\|null | Наблюдаемое отклонение от дискретной высоты. |
| `confidence` | Confidence\|null | Качество с объявленным смыслом. |
| `source_candidates` | `{source_part_id:UUID,confidence:Confidence\|null}[]` | Выбор партии. |
| `roles` | string[] | melody/chord/bass/ornament; пустой массив — роль не установлена. |
| `pitch_contour_ref` | Ref\|null | Техники и диагностика. |
| `model_velocity` | number\|null | Значение модели, не измеренная сила щипка. |
| `predecessors` | EventRef[] | Происхождение изменённого события. |

NoteChangeSet.data: `parent_set_ref:Ref`, `result_set_ref:Ref`, `changes:{change_id:UUID,action:insert|drop|move|merge|split,before:EventRef[],after:EventRef[],reason_code:string}[]`. Неизменённое событие может сохранять ID; изменённое получает новый ID и predecessors. Сравнение моделей не опирается на равенство ID.

### 6.4. RhythmAnalysis и опорные точки

Пишет rhythm; читают chords, strums, quantize, export, плеер и оценщик.

| Поле | Тип | Использование |
| --- | --- | --- |
| `rhythm_revision` | UUID | Фиксируется в зависимых музыкальных документах. |
| `source_asset_id` | UUID | Шкала оригинала. |
| `selected_hypothesis_id` | UUID\|null | Null при отсутствии пригодной интерпретации. |
| `hypotheses` | RhythmHypothesis[] | Альтернативы не смешиваются в одной сетке. |
| `raw_output_ref` | Ref\|null | Повтор интерпретации без inference. |
| `anchors_ref` | Ref\|null | Ручные/эталонные опорные точки. |

RhythmHypothesis:

| Поле | Тип | Использование |
| --- | --- | --- |
| `hypothesis_id` | UUID | Выбор интерпретации. |
| `beats` | `{beat_id:UUID,source_sec:Sec,quarter_position:Beat,confidence:Confidence\|null}[]` | Доли с явной единицей четверти. |
| `downbeat_ids` | UUID[] | Подмножество beats, начала тактов. |
| `meter_segments` | `{start_quarter:Beat,end_quarter:Beat,numerator:int,denominator:int,origin:assumed\|detected\|manual\|reference}[]` | В baseline 4/4 с origin=assumed. |
| `time_map` | `{interpolation:piecewise_linear,points:{source_sec:Sec,quarter_position:Beat}[],extrapolated_spans:SourceSpan[]}` | Основное соответствие исходного времени и музыкальной позиции. |
| `tempo_segments` | `{start_quarter:Beat,end_quarter:Beat,quarter_bpm:number>0}[]` | Производное представление той же карты для экспорта/показа. |
| `coverage` | SourceSpan[] | Область применимости. |
| `issues` | Issue[] | Половинный/двойной темп, паузы и неоднозначное начало. |

Time_map.points монотонны по обеим координатам; темп согласован с наклоном отрезков. Quarter_position отсчитывается от первого полного такта; затакт может иметь отрицательную позицию. Исходные времена нот не меняются. Режим constant строит равномерную карту по тем же обнаруженным долям с сохранённой политикой подбора.

RhythmAnchors.data: `source_asset_id:UUID`, `origin:manual|reference`, `points:{source_sec:Sec,quarter_position:Beat}[]`, `meter_segments` того же типа. Пишет пользовательский ввод или импортёр разметки, хранит JSON и передаёт входом anchors. Он необязателен при обычном запуске.

### 6.5. GuitarPartSelection

Основную партию на всю запись определяет Python. Базовая политика auto_activity_v1 выбирает различимую гитарную партию с наибольшей суммой подтверждённых active-интервалов; наложения внутри партии считаются один раз, unknown не считается тишиной. Пороги активности и близости результатов закрепляются в профиле на dev. При близких оценках используется стабильный порядок source_part_id, результат помечается primary_ambiguous; это техническое правило, а не оценка музыкальной значимости. Если unknown-интервалы другого кандидата могут изменить сравнение, выбор также помечается неоднозначным. При недостаточном покрытии или ненадёжной идентичности сохраняются диагностика и ограничения оценки; свойства спорных выбранных событий не получают разрешений evaluation_mask. Если различимых кандидатов нет, select возвращает частичный результат/ошибку, не выдумывая две партии. Baseline использует единственный источник. Пользовательский запрос выбора не предусмотрен.

| Поле GuitarPartSelection | Тип | Кто использует |
| --- | --- | --- |
| `selection_revision` | UUID | Зависимые слои и TabRevision. |
| `source_analysis_ref`, `note_set_ref` | Ref | Источники и полный набор наблюдений. |
| `primary_part_id` | UUID | Основной источник; в baseline единственный. |
| `method` | single_source\|auto_activity | Автоматическая политика закреплена в policy_version. |
| `policy_version` | string | Воспроизводимость отбора. |
| `primary_candidates` | `{source_part_id:UUID,active_duration_sec:Sec,unknown_duration_sec:Sec}[]` | Основание автоматического выбора. |
| `primary_ambiguous` | bool | Близкие оценки или недостаточное покрытие. |
| `selected_intervals` | `{span:SourceSpan,source_part_id:UUID,review_required:bool}[]` | Аккорды, бой, квантование. |
| `included` | SelectedObservation[] | Конкретные выбранные события. |
| `excluded` | `{observation:EventRef,reason_code:string}[]` | Не вошедшие события. |
| `switches` | `{source_sec:Sec,from_part_id:UUID,to_part_id:UUID,review_required:bool}[]` | Проверка и пометки переходов; редактор — post-MVP. |
| `issues` | Issue[] | Неразрешённые источники/продолжения. |

SelectedObservation: `observation:EventRef`, `source_part_id:UUID`, `selected_span:SourceSpan`, `attack_included:bool`, `review_required:bool`, `excluded_properties:string[]`. Исходные границы — в NoteObservation, выбранные — здесь. Если нота началась до перехода, attack_included=false; новая атака не создаётся. До правки проблемные атака/удержание исключены из оценки; продолжение не связывается автоматически с нотой другого исполнителя.

### 6.6. ChordAnalysis и StrumAnalysis

Оба документа: `source_asset_id:UUID`, `rhythm_revision:UUID`, `selection_revision:UUID`, `layer:Layer<T>`. Пишут chords/strums; читают quantize, редактор (post-MVP), оценщик. В baseline availability=not_run, events=null; сохраняется отдельный маленький документ для явного входа quantize.

| Событие | Поля |
| --- | --- |
| ChordEvent | chord_id:UUID, source_span:SourceSpan, scope:guitar/accompaniment, symbol:Property&lt;string&gt;, inversion:Property&lt;string&gt;, source_part_ids:UUID[], observation_refs:EventRef[], issues:Issue[]. Подтверждённое отсутствие обозначается symbol=no_chord, неизвестность — state=unknown. |
| StrumEvent | strum_id:UUID, source_sec:Sec, source_part_ids:UUID[], observation_refs:EventRef[], direction:Property&lt;down/up&gt;, muted:Property&lt;bool&gt;, accented:Property&lt;bool&gt;, pattern:Property&lt;string&gt;, issues:Issue[]. |

Здесь сохраняются акустические времена; нотные позиции появляются в ScoreDraft. Аккорд сопровождения не заставляет удалять подтверждённую гитарную ноту. Unknown направления не удаляет сам удар. Единое имя слоя в снимке и API — strums; StrumAnalysis и StrumEvent сохраняют акустические времена, а strum_positions — музыкальные позиции. Плоские TabStrum/strumming не используются как отдельный первичный формат.

### 6.7. ScoreDraft

Пишет quantize; читают fingering, assemble, редактор (post-MVP) и оценщик.

| Поле | Тип | Использование |
| --- | --- | --- |
| `score_revision` | UUID | Версия нотной интерпретации. |
| `rhythm_ref`, `selection_ref`, `note_set_ref` | Ref | Неизменяемые источники. |
| `chords_ref`, `strums_ref` | Ref | В том числе not_run. |
| `techniques_ref`, `lyrics_ref`, `arrangement_ref` | Ref\|null | Расширения; null, если не подключены. |
| `measures` | Measure[] | Такты с фактической длиной. |
| `voices` | `{voice_id:UUID,label:string}[]` | Нотные линии, не идентичность исполнителя. |
| `notes` | ScoreNote[] | Ноты записи до назначения струн. |
| `rests` | `{rest_id:UUID,position:ScorePosition,duration_beats:Beat}[]` | Явные паузы. |
| `chord_positions` | `{chord:EventRef,position:ScorePosition,duration_beats:Beat}[]` | Привязка гармонии. |
| `strum_positions` | `{strum:EventRef,position:ScorePosition}[]` | Привязка ударов. |
| `annotation_positions` | `{event:EventRef,position:ScorePosition,duration_beats:Beat\|null}[]` | Техники/слова при включении расширений. |
| `issues` | Issue[] | Конфликты слоёв и длительностей. |

Measure: `measure_id:UUID`, `number:int>=1`, `start_quarter:Beat`, `duration_beats:Beat`, `numerator:int`, `denominator:int`, `is_pickup:bool`. Для затакта длина меньше номинальной, start_quarter может быть отрицательным.

ScorePosition: `measure_id:UUID`, `voice_id:UUID`, `beat:Beat` от начала такта. Аккорды и бой могут использовать отдельный аннотационный голос.

| Поле ScoreNote                   | Тип                                                | Использование                                                                            |
| -------------------------------- | -------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| `score_note_id`                  | UUID                                               | Струны, редактор (post-MVP), mapping, тренировка.                                                   |
| `observation_refs`               | EventRef[]                                         | Для ручной вставки пусто, происхождение — операция правки.                               |
| `generated_note_ref`             | EventRef\|null                                     | Нота из ArrangementPlan; null для обычной транскрипции.                                  |
| `position`                       | ScorePosition                                      | Музыкальная позиция.                                                                     |
| `duration_beats`                 | Beat&gt;0                                          | Длительность части внутри такта.                                                         |
| `pitch_midi`                     | int 0..127                                         | Высота нотной гипотезы.                                                                  |
| `selected_span`                  | SourceSpan\|null                                   | Исходный интервал выбранного исполнения; null для ручной вставки без аудиосвидетельства. |
| `attack_kind`                    | attack\|continuation\|unknown                      | Новая атака или удержание.                                                               |
| `tie_group_id`                   | UUID\|null                                         | Общая удерживаемая нота.                                                                 |
| `tie_previous_id`, `tie_next_id` | UUID\|null                                         | Связанные score_note_id.                                                                 |
| `quantization_error`             | `{onset_sec:number\|null,offset_sec:number\|null}` | Нотная граница минус исходная; null для неприменимой границы части лиги.                 |
| `edit_operation_ids`             | UUID[]                                             | Применённые правки.                                                                      |
| `issues`                         | Issue[]                                            | В том числе продолжение при смене источника.                                             |

Одна исходная нота может дать несколько связанных ScoreNote. Для частей через такт selected_span сохраняет соответствующую часть выбранного исполнения, а полные исходные границы доступны по observation_refs. Лига не доказывается одним совпадением высоты между разными источниками. Пауза записи не доказывает акустическую тишину при неполном распознавании.

ScoreNote в Python и в Tab.content сохраняет один score_note_id; MatchResult и ExpectedOccurrence ссылаются на тот же UUID без перенумерации при выдаче через API. Observation_id обозначает исходное наблюдение, а expected_occurrence_id — отдельное исполнение ноты; они не заменяют score_note_id.

### 6.8. FingeringResult

Пишет fingering; читают assemble и оценщик.

| Поле | Тип | Использование |
| --- | --- | --- |
| `score_ref` | Ref | Точный ScoreDraft. |
| `instrument` | Instrument | Высоты и доступные позиции. |
| `strategy`, `preset_version` | string | Политика поиска и удобства. |
| `assignments` | `{score_note_id:UUID,string_number:int,fret:int,finger:int\|null,barre_id:UUID\|null}[]` | Finger/barre_id null в baseline. |
| `unresolved` | `{score_note_ids:UUID[],reason:no_position\|holding_conflict\|budget_exhausted,candidate_count:int}[]` | Пометки нерешённых мест без подстановки произвольного лада; редактор — post-MVP. |
| `cost` | `{span:number,position_shift:number,string_change:number,weighted_total:number}` | Сравнение при одной версии функции стоимости. |
| `search` | `{candidate_count:int,explored_count:int,limit_reached:bool}` | Отличает бюджет от доказанной невозможности. |
| `issues` | Issue[] | Диагностика поиска. |

Удержания и части лиги сохраняют струну. Жёсткие ограничения проверяются независимо от стоимости. Ноты не удаляются ради удобства.

### 6.9. TabRevision, ValidationReport и маска оценки

Пишет assemble; Go принимает; export, редактор (post-MVP), плеер и тренировка читают. Кандидат — JSON в artifacts, принятый снимок — tab_revisions.content у Go.

| Поле TabRevision | Тип | Использование |
| --- | --- | --- |
| `revision_id` | UUID | Точная редакция; не версия схемы. |
| `parent_revision_id` | UUID\|null | Предыдущая редакция при правке. |
| `analysis_run_id` | UUID | Происхождение анализа. |
| `score_ref`, `fingering_ref`, `rhythm_ref`, `selection_ref` | Ref | Источники и повторный экспорт. |
| `instrument` | Instrument | Строй отображаемой табулатуры. |
| `score_snapshot` | ScoreDraft.data | Самодостаточные ноты/паузы/связи. |
| `assignments`, `unresolved` | Как в FingeringResult | Конкретные позиции и неготовые места. |
| `annotation_snapshot` | `{chords:Layer<ChordEvent>,strums:Layer<StrumEvent>}` | Подписи без повторного запуска анализа. |
| `edit_operation_ids` | UUID[] | Принятые операции. |
| `content_origin` | transcription\|arrangement | Извлечение или создание музыки. |
| `evaluation_mask` | EvaluationPermission[] | Допустимые свойства эталона. |
| `structural_state` | unchecked\|valid\|invalid | Структурные проверки. |
| `review_state` | content_unverified\|needs_review\|reviewed | Содержательная проверка. |
| `validation_ref` | Ref | Отчёт проверок. |

EvaluationPermission: `target:EventRef`, `property:attack|pitch|hold|harmony|strum_direction|muting|accent`, `allowed:bool`, `reason_code:string`, `evidence_refs:Ref[]`. В baseline разрешений нет; отсутствие разрешения равно запрету. Confidence или нажатие «принять» не доказывает правильность всех свойств.

ValidationReport.data: `revision_id:UUID`, `checks:{check_name:string,passed:bool,issue_ids:UUID[]}[]`, `issues:Issue[]`, `allowed_exports:string[]`, `structural_state:unchecked|valid|invalid`. Сборщик заранее выделяет ID обоих документов: отчёт хранит revision_id, а не Ref на ещё не записанный JSON. Так не возникает цикла хешей.

Tab.content в API содержит весь Document\<TabRevision> без преобразования в прежний плоский TabContent; Tab.revision_id совпадает с content.data.revision_id. Go хранит tab_id и связь с revision_id в целевой таблице tab_revisions и в оболочке ответа API; поле tab_id не добавляется в неизменяемый музыкальный документ Python. После подключения редактора публикация не меняет JSON: состояние draft/published и указатель редакции хранятся Go отдельно.

### 6.10. ExportBundle и DisplayMapping

Пишет export; читают Go и просмотрщик.

| Поле ExportBundle | Тип | Использование |
| --- | --- | --- |
| `revision_id` | UUID | Экспорты одной редакции. |
| `tab_revision_ref` | Ref | Первоисточник. |
| `items` | `{format:string,state:available\|unsupported\|failed,artifact_ref:Ref\|null,losses:Issue[]}[]` | Экспорты или причины недоступности. |
| `display_mapping_ref` | Ref | Связь нот и отображения. |
| `exporter_version` | string | Воспроизводимость. |

DisplayMapping.data: `revision_id:UUID`, `display_artifact_ref:Ref`, `importer:{name:string,version:string}`, `entries:{score_note_id:UUID,observation_refs:EventRef[],external_address:string}[]`.

External_address — адрес, определённый адаптером формата, например track/measure/voice/beat/note. После импорта просмотрщик строит временную таблицу external_address → объект AlphaTab. Устойчивость внутренних ID AlphaTab между разными импортами не предполагается. Отсутствие связи даёт Issue и отключает точную подсветку соответствующего элемента.

MIDI и MusicXML — производные представления. Потерянные в них confidence, источник и внутренние ID остаются в JSON. Неподдержанная техника отмечается в losses, а не исчезает молча.

## 7. Примеры передачи и прохождения полей

### 7.1. StageRequest для аппликатуры

Полный JSON запроса; хеши и размеры иллюстративные, не относятся к существующим файлам.

```json
{
  "run_id": "11111111-1111-4111-8111-111111111111",
  "stage_name": "fingering",
  "attempt_id": "22222222-2222-4222-8222-222222222222",
  "input_refs": {
    "score": {
      "artifact_id": "33333333-3333-4333-8333-333333333333",
      "document_id": "44444444-4444-4444-8444-444444444444",
      "artifact_type": "score",
      "content_type": "application/json",
      "sha256": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "size_bytes": 4096,
      "contract_type": "ScoreDraft",
      "schema_version": "1.0",
      "storage": {
        "backend": "local",
        "space": "artifacts",
        "object_key": "runs/11111111-1111-4111-8111-111111111111/stages/quantize/55555555-5555-4555-8555-555555555555/33333333-3333-4333-8333-333333333333.json"
      }
    }
  },
  "config_ref": {
    "artifact_id": "66666666-6666-4666-8666-666666666666",
    "document_id": "77777777-7777-4777-8777-777777777777",
    "artifact_type": "generation_config",
    "content_type": "application/json",
    "sha256": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
    "size_bytes": 2048,
    "contract_type": "GenerationConfig",
    "schema_version": "1.0",
    "storage": {
      "backend": "local",
      "space": "artifacts",
      "object_key": "runs/11111111-1111-4111-8111-111111111111/config.json"
    }
  },
  "input_fingerprint": "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
  "base_revision_ref": null,
  "edits_ref": null
}
```

Fingering читает score.data.notes: высоту, позицию, длительность и лиги; config.data.instrument: строй и диапазон. Он сохраняет FingeringResult, затем manifest с outputs.fingering и возвращает StageResult. Assemble получает прежний score и новый fingering независимо. Замена оптимизатора не меняет ScoreDraft.

### 7.2. Путь одной ноты

| Шаг | Что сохраняется |
| --- | --- |
| Transcribe | observation_id=N1, source_start_sec=0.51, source_end_sec=1.04, pitch_midi=64. |
| Select | Ссылка на N1; selected_span=[0.51,1.04), attack_included=true. |
| Rhythm | Quarter_position=1 соответствует 0.50 с, quarter_position=2 — 1.05 с. |
| Quantize | score_note_id=S1, beat=1, duration_beats=1, ссылка на N1, onset error=-0.01 с, offset error=+0.01 с. Исходные 0.51/1.04 остаются в NoteObservation. |
| Fingering | При Standard E/capo 0: S1 → струна 1, лад 0. |
| Export | Mapping связывает S1, N1 и адрес ноты в отображаемом файле. |
| Плеер | Время исходника переводится по time_map, подсвечивается объект по mapping. |

N1/S1 здесь — сокращённые подписи UUID, не допустимые значения схемы. Пример иллюстрирует разделение полей, а не качество реальной модели.

## 8. Go ↔ Python: каналы и сообщения

### 8.1. Предлагаемые каналы RabbitMQ

| Направление | Exchange / routing key | Сообщение | Получатель |
| --- | --- | --- | --- |
| Go → Python | audio.commands / generation.start | StartCommand | Python-входной обработчик, затем Celery. |
| Python → Go | audio.events / analysis.progress | AnalysisEvent progress | Go inbox consumer. |
| Python → Go | audio.events / analysis.completed | AnalysisEvent completed | Go inbox consumer. |
| Python → Go | audio.events / analysis.failed | AnalysisEvent failed | Go inbox consumer. |
| Go → Python | audio.commands / stage.decision | StageDecision | Python-обработчик передаёт решение менеджеру графа. |

Go отправляет JSON этого протокола модулю управления обработкой и выполнения задач. Внутри модуля входной обработчик проверяет сообщение, менеджер графа определяет стадии по закреплённой конфигурации, а Celery передаёт задачи воркерам. Go не воспроизводит сериализацию Celery и не задаёт последовательность стадий; принятые состояния и результаты принадлежат Go.

Очереди внешних команд отделены от внутренних очередей Celery — preprocess/gpu_separation/gpu_transcription/cpu_rhythm/cpu_music. Они могут использовать один RabbitMQ. Обработчик входит в общий Python-проект и может работать отдельным процессом из того же образа; CPU/GPU-воркеры выполняют вычисления. Локальный CLI вызывает тот же менеджер графа через локальный исполнитель.

### 8.2. Поля сообщений

StartCommand: `schema_version:string`, `command_id:UUID`, `job_id:UUID`, `run_id:UUID`, `correlation_id:UUID`, `created_at:UTC`, `request_ref:Ref`.

| Поле AnalysisEvent | Тип | Кто использует |
| --- | --- | --- |
| `schema_version` | string | Версия схемы сообщения. |
| `event_id` | UUID | Дедупликация inbox, повтор сохраняет ID. |
| `job_id`, `run_id`, `correlation_id` | UUID | Проверка актуального запуска Go. |
| `event_type` | progress\|completed\|failed | Выбор обработчика. |
| `stage_name` | string\|null | Для стадии; null у итогового completed. |
| `attempt_id` | UUID\|null | Попытка, если событие связано со стадией. |
| `stage_sequence` | int&gt;=0 | Порядок в пределах попытки, общего порядка параллельных ветвей нет. |
| `created_at` | UTC | Диагностика, не единственный критерий порядка. |
| `stage_result_ref` | Ref\|null | StageResult при готовности стадии. |
| `result_manifest_ref` | Ref\|null | Итоговый manifest при completed. |
| `error` | `{code:string,message:string,retryable:bool}\|null` | Причина failed. |

StageDecision: `command_id:UUID`, `job_id:UUID`, `run_id:UUID`, `stage_name:string`, `attempt_id:UUID`, `manifest_ref:Ref`, `decision:accepted|rejected`, `reason_code:string|null`. Решение сохраняется Go в analysis_stages, сообщение отправляется через outbox той же транзакции. Потеря сообщения восстанавливается повторной доставкой или запросом сохранённого решения, а не новым inference.


### 8.3. Принятие результата

Go проверяет зарегистрированную актуальную попытку, входной отпечаток, namespace ключей, наличие/размер/тип объектов и SHA-256. Сначала хеш вычисляется чтением объекта; проверенная checksum хранилища может заменить это чтение. HEAD и произвольная метаинформация, записанная отправителем, не доказывают совпадение байтов. Затем Go проверяет JSON и в транзакции записывает inbox, принимает manifest стадии и создаёт StageDecision в outbox. Зависимая стадия запускается после accepted. Failed-результат без manifest фиксирует failed попытки и не создаёт StageDecision с несуществующим manifest; новая попытка регистрируется по правилам §8.5.

RunManifest.data: run_id:UUID, config_ref:Ref, stages:{stage_name:string,attempt_id:UUID,manifest_ref:Ref}[], outputs:map<string,Ref>.

Completed ссылается на Document<RunManifest> с outputs.tab_revision, validation, exports, display_mapping и ссылками на принятые стадии. Go проверяет обязательные выходы профиля и согласованно сохраняет Tab, редакцию, метаданные экспортов и состояние Job. Принятая автоматическая ревизия доступна в MVP; публикация ручной версии относится к post-MVP. Needs_review допустим при наличии обязательных результатов, но не заменяет неудачу обязательного экспорта.

Python не пишет SQL, а Celery result backend не служит реестром принятого бизнес-результата. Дубликат события не создаёт вторую редакцию, старый attempt не регрессирует состояние Job. Файлы до принятия manifest — ещё не результат для зависимых стадий.

### 8.4. Приём команд и восстановление

1. Обработчик проверяет схему сообщения, поддерживаемую schema_version у StartCommand, идентификаторы и ссылки. По request_ref читает GenerationRequest и закреплённую конфигурацию. Перед запуском проверяется актуальность run по реестру Go; вычислительный граф выбирается в Python.
2. Повторная доставка сохраняет command_id и run_id. Она не создаёт новый AnalysisRun или новую попытку стадии. Менеджер сверяет состояние выполнения: принятые результаты переиспользуются, завершённый запуск не начинается заново. Смена содержимого при тех же идентификаторах считается ошибкой протокола.
3. До постановки Celery менеджер регистрирует попытку через внутренний API Go: attempt_id назначает Python, Go атомарно закрепляет актуальную попытку. Повтор регистрации имеет тот же ID и содержимое. После сохранения попытки задачи публикуются с подтверждением брокера. StartCommand подтверждается RabbitMQ (ACK) после успешной постановки необходимых начальных задач. Команды и задачи используют durable-очереди и persistent-сообщения. ACK не ждёт окончания распознавания.
4. Сбой до публикации оставляет команду для повторной доставки. Сбой после публикации, но до ACK может повторно поставить ту же задачу. Одного task_id Celery недостаточно для дедупликации: runtime проверяет run/stage/attempt, а Go идемпотентно принимает результат актуальной попытки. Повторные вычисления при восстановлении допустимы; повторное принятие результата и независимое продолжение графа — нет.
5. StageDecision применяется к указанной попытке; зависимые задачи запускаются только после accepted всех нужных результатов. Дубликат решения безопасен; после перезапуска состояние восстанавливается через внутренний API Go. ACK отправляется после обработки команды; тяжёлый воркер не занят ожиданием решения.
6. Временная недоступность брокера, Go или хранилища обрабатывается ограниченными повторами с задержкой. Неверный формат или неподдерживаемая версия направляются в DLQ с диагностикой. Для корректно определённого запуска окончательная ошибка входа передаётся Go событием failed. Межъязыковые примеры и сбои на границе публикации/ACK проверяются при интеграции.

### 8.5. Внутренний API состояния

Маршруты доступны сервису Python по отдельной сервисной авторизации, не пользовательскому токену. Они не выбирают граф и не запускают модели.

| Маршрут | Запрос | Ответ |
| --- | --- | --- |
| GET /internal/audio/runs/{run_id} | run_id | RunSnapshot: state, request_ref, config_ref, result_manifest_ref, attempts:AttemptSnapshot[] (текущая попытка каждой стадии). |
| PUT /internal/audio/runs/{run_id}/stages/{stage_name}/attempts/{attempt_id} | AttemptRegistration: input_fingerprint:Hash, expected_previous_attempt_id:UUID\|null | AttemptSnapshot; 201 при создании, 200 для того же повтора, 409 при конфликте. |
| GET /internal/audio/runs/{run_id}/stages/{stage_name}/attempts/{attempt_id}/decision | ID в пути | AttemptSnapshot с decision=null до решения; 404 только для неизвестной попытки. |

AttemptSnapshot: attempt_id:UUID, stage_name:string, input_fingerprint:Hash, state:pending/running/proposed/accepted/rejected/failed, result_ref:Ref|null, manifest_ref:Ref|null, decision:accepted/rejected|null, reason_code:string|null. Все ID пути сверяются с записью. expected_previous_attempt_id обеспечивает атомарное сравнение с текущей попыткой; новая разрешена только после failed/rejected. Непринятую живую попытку не вытесняет параллельный менеджер: при 409 он читает текущую запись и использует её, а не создаёт новый ID. Зависшие попытки backend переводит в failed после проверки таймаута; повтор создаёт новый ID. Повторное выполнение одной зарегистрированной попытки допустимо, повторная приёмка и два продолжения графа — нет. Сбой публикации восстанавливается повторной постановкой той же попытки.

AnalysisEvent с stage_name/attempt_id означает событие стадии; stage_result_ref обязателен для completed/failed стадии. Итоговый completed имеет stage_name=null, attempt_id=null и result_manifest_ref. Progress не принимает результат. Для сообщений и API используются общие схемы; статические имена очередей и retry/DLQ задаются настройками развёртывания. Каждая сторона сохраняет идентификаторы при повторной доставке.

## 9. Редактор, публикация и плеер

### 9.1. Предлагаемые операции API

Маршруты редактирования, истории ручных версий и публикации в этой таблице относятся к post-MVP.  Получение результата и PlaybackBundle необходимо уже в MVP. User_id берётся из авторизации Go.

| Операция | Запрос | Ответ и запись |
| --- | --- | --- |
| POST /api/v1/tabs/{tab_id}/edits | RevisionEditBatch | 202: edit_batch_id, recompute_run_id; Go сохраняет операции и команду пересчёта через outbox. |
| GET /api/v1/tabs/{tab_id}/revisions/{revision_id} | ID в пути | Принятый TabRevision из tab_revisions.content. |
| POST /api/v1/tabs/{tab_id}/publish | revision_id:UUID, expected_published_revision_id:UUID\|null | Опубликованная ссылка либо 409 при конфликте; обновление указателя атомарно. |
| GET /api/v1/tabs/{tab_id}/revisions/{revision_id}/playback | ID в пути | PlaybackBundle, временные ссылки. |

RevisionEditBatch.data: `operation_batch_id:UUID`, `base_revision_id:UUID`, `operations:EditOperation[]`. Повтор ID с тем же содержимым возвращает прежний результат, с другим — конфликт.

EditOperation: `operation_id:UUID`, `type:string`, `target_ids:UUID[]`, `payload:object`, `intent:correction|arrangement`, `protect_fields:string[]`. Payload имеет закрытую схему по type:

| type | Поля payload | Пересчёт |
| --- | --- | --- |
| set_pitch | pitch_midi:int | Нотная гипотеза, аппликатура, сборка, экспорт. |
| set_timing | position:ScorePosition, duration_beats:Beat | Голоса/удержания, аппликатура, сборка, экспорт. |
| set_fingering | string_number:int, fret:int | Проверка аппликатуры, сборка, экспорт. |
| set_rhythm | anchors_ref:Ref | Новая RhythmAnalysis, квантование и зависимые слои. |
| set_instrument | instrument:Instrument | Проверка диапазона и аппликатура; изменение звуковых высот только явной отдельной операцией. |
| set_switch | source_sec:Sec, from_part_id:UUID, to_part_id:UUID | Select, проверка продолжений и зависимые стадии. |
| insert_note | position:ScorePosition, duration_beats:Beat, pitch_midi:int | Новая нота с происхождением операции, затем аппликатура/экспорт. |
| delete_note | Пустой объект | Зависимые голоса/удержания, аппликатура, сборка, экспорт. |
| restore_revision | revision_id:UUID | Новая редакция на основе выбранной; прежние не удаляются. |

Удаление ложной распознанной ноты с intent=correction отличается от намеренного упрощения с intent=arrangement. Защищённые поля переносятся или дают явный конфликт. Смена модели получает отдельный GenerationRequest, не стирая ручные версии.

### 9.2. PlaybackBundle и локальные часы

| Поле PlaybackBundle | Тип | Кто читает |
| --- | --- | --- |
| `revision` | Document&lt;TabRevision&gt; | AlphaTab-адаптер и тренировка. |
| `rhythm` | Document&lt;RhythmAnalysis&gt; | Курсор, метроном, сопоставление исполнения. |
| `display_mapping` | Document&lt;DisplayMapping&gt; | Связь нот и отображения. |
| `audio_items` | `{asset_id:UUID,role:source\|stem,instrument_class:string\|null,source_part_ids:UUID[],artifact_id:UUID,audio_asset:Document<AudioAsset>}[]` | Плеер/микшер. |
| `downloads` | `{artifact_id:UUID,url:string,expires_at:UTC\|null}[]` | Только получение файлов, URL не переходят в сохраняемые документы. |
| `available_modes` | string[] | Доступные режимы плеера/тренировки. |

В baseline объект собирает локальный адаптер: downloads содержит HTTP URL только к выбранной папке и expires_at=null. В MVP Go выдаёт presigned URL после проверки владельца; по истечении ссылки обновляется downloads, а не редакция.

PlaybackSegment: `segment_id:UUID`, `pass_index:int>=0`, `source_start_sec:Sec`, `source_end_sec:Sec|null`, `context_start_sec:Sec`, `speed:number>0`, `processing_delay_sec:Sec`. Плеер создаёт в памяти, тренировка сохраняет в TrainingSession. Source time = source_start_sec + speed × (context_time − context_start_sec − processing_delay_sec). После seek/loop/смены скорости создаётся новый сегмент.

Go собирает PlaybackBundle по принятой ревизии; ID и Ref проверяются между документами. AudioAsset задаёт time_transform каждой аудиокопии; source_part_ids может быть пустым для оригинала. Отсутствие связи не выдумывается. GET /api/v1/tabs/{tab_id}/revisions/{revision_id}/exports возвращает Document<ExportBundle>. Первый формат отображения — MusicXML; дополнительные экспорты не блокируют результат, если не включены в required_outputs.

Исходник проигрывается по своей шкале, курсор переводится через time_map. Синтез может играть квантованную гипотезу; режим времени задан явно. В baseline достаточно 1×.

## 10. Модули проверки игры и хранение событий

### 10.1. Браузерные входы и выходы

| Модуль | Вход | Выход | Где находится |
| --- | --- | --- | --- |
| Захват | Устройство, настройки getUserMedia | CaptureBlock | PCM — локальный кольцевой буфер, без передачи серверу. |
| Калибровка | CaptureBlock, тестовый выход, сведения маршрута | CalibrationProfile | IndexedDB; снимок параметров в сессии. |
| Детекция атак | CaptureBlock | PerformanceObservation с attack | AudioWorklet или Worker → сопоставление; журнал в IndexedDB. |
| Детекция высоты/гармонии | CaptureBlock, режим, ожидаемая область | PerformanceObservation с pitches/harmony | AudioWorklet или Worker → сопоставление; IndexedDB. |
| Сопоставление | Наблюдения, принятая TabRevision, RhythmAnalysis, PlaybackSegment, CalibrationProfile | MatchResult | Память и журнал сессии. |
| Скоринг | MatchResult, evaluation_mask, возможности детектора, правила режима | PropertyResult, TrainingReport | Память, IndexedDB, затем Go. |
| Подсветка/буферизация | PropertyResult, DisplayMapping | UI и TrainingEventBatch | Неподтверждённое — IndexedDB, подтверждённое — Go. |

### 10.2. Точные структуры локальных данных

CaptureBlock не JSON-файл: `stream_id:UUID`, `sample_start:int>=0`, `sample_rate_hz:int>0`, `samples:Float32Array`, `channel_count:int>0`, `discontinuity:bool`. При вынесении анализа в Worker массив передаётся через MessagePort/SharedArrayBuffer; метаданные идут рядом. Распознавание допускается и в AudioWorklet при подтверждённой устойчивости аудиопотока.

CalibrationProfile.data: `calibration_id:UUID`, `device_route_key:string`, `sample_rate_hz:int`, `method:loopback|acoustic|manual`, `offset_sec:number`, `uncertainty_sec:Sec`, `measured_at:UTC`, `usable:bool`, `issues:Issue[]`. Оценка времени исполнения = время наблюдения в общей шкале минус offset_sec. Смена маршрута требует проверки пригодности.

PerformanceObservation: `observation_id:UUID`, `stream_id:UUID`, `sample_start:int`, `sample_end:int`, `detector_mode:string`, `attack:Property<bool>`, `voicing:Property<bool>`, `pitches:{midi:number,confidence:Confidence|null}[]`, `harmony:Property<string>`, `quality_issues:Issue[]`, `state:provisional|final`. Пустой pitches при неизвестном результате не означает доказанную тишину; причина указывается в quality_issues. Voicing различает подтверждённое отсутствие высотного звучания и неизвестность.

MatchResult: `match_id:UUID`, `expected_occurrence_id:UUID|null`, `score_note_id:UUID|null`, `performance_observation_ids:UUID[]`, `relation:matched|missed|extra|uncertain`, `timing_deviation_sec:number|null`, `alignment_offset_sec:number|null`, `state:provisional|final`, `issues:Issue[]`. Extra не обязан иметь score_note_id. timing_deviation_sec — единое поле в секундах для сопоставления; миллисекунды вычисляются только для отображения. Систематическая ошибка ритма не стирается alignment_offset.

PropertyResult: `result_id:UUID`, `expected_occurrence_id:UUID|null`, `match_id:UUID`, `property:string`, `state:correct|error|uncertain|excluded|not_supported`, `error_kind:string|null`, `measured_value:number|null`, `unit:string|null`, `reason_code:string`. Высота, время и удержание имеют независимые результаты. При измерении отклонения атаки measured_value берётся из MatchResult по match_id, unit=sec; это оценка того же измерения, а не второй независимый расчёт. Пропущенная атака — error_kind=missed после окна ожидания, не при любом отсутствии pitch.

### 10.3. TrainingSession и TrainingReport

| Поле TrainingSession | Тип | Кто использует |
| --- | --- | --- |
| `session_id` | UUID | Генерирует клиент до передачи; Go проверяет владельца и повторы. В API везде session_id; training_sessions.id может хранить тот же UUID. |
| `tab_id`, `revision_id` | UUID | Точный эталон, а не изменяемая текущая Tab. |
| `range` | `{from_measure_id:UUID,from_beat:Beat,to_measure_id:UUID,to_beat:Beat}` | Полуоткрытая область упражнения, не обязательно вся песня. |
| `mode` | backing\|free_tempo | Часы фонограммы или отслеживание позиции. |
| `detector_version`, `matcher_version`, `scorer_version` | string | Воспроизводимость и сопоставимость. |
| `calibration` | CalibrationProfile.data | Снимок применённой калибровки. |
| `playback_segments` | PlaybackSegment[] | Seek/loop/скорости. |
| `clock_mapping` | `{stream_id:UUID,sample_rate_hz:int,points:{sample_index:int,context_sec:Sec}[],uncertainty_sec:Sec}[]` | Соответствие отсчётов микрофона часам AudioContext и дрейф. |
| `capabilities` | string[] | Поддержанные свойства детектора. |
| `policy_ref` | Ref | Версия допусков/неопределённости. |
| `started_at` | UTC | Начало. |
| `finished_at` | UTC\|null | Null до завершения. |

ExpectedOccurrence: `expected_occurrence_id:UUID`, `score_note_id:UUID`, `pass_index:int`, `playback_segment_id:UUID|null`, `expected_source_sec:Sec`, `expected_session_sec:Sec|null`. Формируется при исполнении упражнения, сохраняется в событиях. Для свободного темпа expected_session_sec может быть null; ритмическая оценка определяется правилами режима. Повтор в loop получает новый occurrence_id.

Clock_mapping использует монотонную кусочно-линейную интерполяцию между парами sample_index/context_sec. Разрыв захвата создаёт новую область отображения. После перевода в общие часы применяется calibration.offset_sec; время завершения вычисления в AudioWorklet или Worker не служит временем сыгранной ноты. Timing_deviation_sec = исправленное время исполнения минус ожидаемое время той же попытки, положительное значение означает опоздание.

TrainingReport.data: `report_id:UUID`, `session_id:UUID`, `revision_id:UUID`, `origin:client|rescore|retranscribe`, `parent_report_id:UUID|null`, `results:PropertyResult[]`, `aggregates:{property:string,candidate_count:int,correct:int,errors:int,uncertain:int,excluded:int,unsupported:int,denominator:int,accuracy:number|null,coverage:number|null}[]`, `formula_version:string`, `input_batch_ids:UUID[]`, `issues:Issue[]`.

Go проверяет агрегаты по событиям и маске: denominator=correct+errors, accuracy=100*correct/denominator. Candidate_count — число случаев проверки свойства до исключений: сумма correct/errors/uncertain/excluded/unsupported. Для лишних атак учитываются и соответствующие extra-события по правилам формулы. Coverage=denominator/candidate_count в диапазоне [0,1]; так исключения не могут незаметно повысить покрытие. При denominator=0 accuracy=null, при candidate_count=0 coverage=null. Сравнение попыток учитывает режим, эталон, область и покрытие. Высота аккорда не проверяется по одной F0. SegmentResults — производная разбивка отчёта: segment_index, полуоткрытый range как в сессии, aggregates того же типа. Отдельных статусов NoteResult и формулы correct/total_notes нет.

### 10.4. Передача и подтверждение

| Маршрут (префикс /api/v1) | Запрос | Ответ / запись |
| --- | --- | --- |
| PUT /api/v1/training/sessions/{session_id} | Document&lt;TrainingSession&gt; | Идемпотентная регистрация; user_id определяет Go, ID пути совпадает с data.session_id. |
| POST /api/v1/training/sessions/{session_id}/batches | TrainingEventBatch | BatchReceipt; Go сохраняет пакет. |
| POST /api/v1/training/sessions/{session_id}/finalize | session:Document&lt;TrainingSession&gt;, final_sequence_number:int, report:Document&lt;TrainingReport&gt; | Принятый report_id; при пропусках — 409 с missing_ranges. |

Регистрация повторяется с тем же документом; другое содержимое при том же session_id — 409. До финализации браузер дополняет локальные журналы. Finalize передаёт окончательный снимок с finished_at: разрешено дополнить playback_segments, clock_mapping и время завершения, но идентификаторы, started_at, область, режим, калибровка, версии, capabilities и policy_ref должны совпадать с регистрацией. Go атомарно сохраняет финальный снимок и отчёт; после этого они неизменяемы.

TrainingEventBatch: `batch_id:UUID`, `sequence_start:int>=1`, `sequence_end:int`, `events:TrainingEvent[]`. TrainingEvent: `event_id:UUID`, `sequence_number:int`, `type:observation|occurrence|match|property_result`, `payload` соответствующего типа выше, `supersedes_event_id:UUID|null`.

Порядок номеров един для всей сессии, пакет не пуст. Повторная отправка сохраняет содержимое. Изменение provisional-решения — новое событие с новым sequence_number, ссылкой на прежний логический observation_id/match_id/result_id и supersedes_event_id, а не замена принятого пакета.

BatchReceipt: `batch_id:UUID`, `accepted_through:int>=0`, `missing_ranges:{from:int,to:int}[]`. Go подтверждает непрерывно принятую последовательность, клиент удаляет из очереди передачи только подтверждённую часть. Данные для локального пересчёта могут храниться отдельно.

Повтор event_id/sequence_number с тем же содержимым безопасен, с другим — 409. Финализация повторяется с прежним результатом и не создаёт вторую сессию.

### 10.5. Серверный пересчёт и добровольное аудио

ReScoreRequest.data: `session_id:UUID`, `source_report_id:UUID`, `event_batch_refs:Ref[]`, `reference_revision_id:UUID`, `rules_ref:Ref`. Go передаёт Python командой, выход — новый TrainingReport, который принимает Go. Если остались только итоговые статусы, пересчёт ограничен агрегатами и это отражается в issues.

Перед запуском пересчёта Go сохраняет неизменяемые снимки принятых пакетов из PostgreSQL в artifacts под `training/{session_id}/batches/{batch_id}.json` и передаёт полученные event_batch_refs. Python читает эти JSON, а не таблицы Go. Повторный снимок использует уже зарегистрированный Ref; несовпадение содержимого при том же batch_id является конфликтом.

ReTranscribeRequest.data добавляет `recording_asset_ref:Ref`, `consent_ref:Ref`, `model_bundle_ref:Ref`. Consent.data: `consent_id:UUID`, `purpose:training_analysis`, `granted_at:UTC`, `retention_until:UTC`, `revoked_at:UTC|null`, `delete_related_audio:bool`. Только после согласия браузер загружает запись. Обучение требует отдельного согласия. Выход — новые PerformanceObservation и TrainingReport с origin=retranscribe; исходный отчёт не перезаписывается.

## 11. Дополнительные модули генератора

| stage_name | Входы | Выходной документ и поля | Потребители / хранение |
| --- | --- | --- | --- |
| techniques | prepared, sources, notes, selection | TechniqueAnalysis: selection_revision:UUID, layer:Layer&lt;{technique_id:UUID,observation_refs:EventRef[],type:Property&lt;string&gt;,source_span:SourceSpan,contour_ref:Ref\|null}&gt;. | Quantize/редактор (post-MVP); JSON и контуры в artifacts. |
| lyrics | prepared, sources; текст пользователя при наличии | LyricsAnalysis: language:Property&lt;string&gt;, text:string, words:{word_id:UUID,text:string,source_span:SourceSpan,confidence:Confidence\|null}[], issues:Issue[]. | Quantize/редактор (post-MVP)/плеер; JSON в artifacts. |
| arrange | rhythm, chords; выбранные ноты/мелодия и разрешение пользователя | ArrangementPlan: parent_score_ref:Ref\|null, instrument:Instrument, allowed_changes:string[], generated_notes:{note_id:UUID,quarter_position:Beat,duration_beats:Beat,pitch_midi:int}[], changes:{action:string,before_ids:UUID[],after_ids:UUID[],reason_code:string}[], issues:Issue[]. | Quantize, затем общие fingering/assemble/export; content_origin=arrangement. |

Нотные позиции слов/техник появляются в ScoreDraft.annotation_positions. Смена ритма пересчитывает позиции, а исходные секунды сохраняются. Дополнительный слой не требует менять NoteObservation.

В режиме arrangement квантователь использует generated_notes как отдельное музыкальное происхождение. Созданные ноты не выдаются за акустические NoteObservation: их observation_refs пусты, а источник задан ссылкой arrangement_ref и ID созданной ноты в происхождении.

## 12. Эксперименты, версии и проверки реализации

DatasetRevision.data: `dataset_id:UUID`, `split_revision:string`, `items:{item_id:UUID,source_asset_ref:Ref,reference_refs:map<string,Ref>,work_group:string,performer_group:string,split:train|dev|test,tags:string[]}[]`.

EvaluationProtocol.data: `protocol_id:UUID`, `version:string`, `metric_names:string[]`, `onset_tolerance_sec:Sec`, `pitch_tolerance_cents:number`, `offset_abs_tolerance_sec:Sec`, `offset_relative_tolerance:number`, `aggregation_unit:work|performer`, `confidence_level:number`, `seed:int`.

ExperimentReport.data: `dataset_ref:Ref`, `protocol_ref:Ref`, `config_refs:Ref[]`, `run_manifest_refs:Ref[]`, `per_item:{item_id:UUID,configuration_id:string,metrics:map<string,number|null>,issues:Issue[]}[]`, `comparisons:{baseline_config:string,candidate_config:string,metric:string,delta:number,ci_low:number|null,ci_high:number|null}[]`, `stage_measurements:{run_id:UUID,stage_name:string,cold_start:bool,elapsed_sec:Sec,peak_ram_bytes:int|null,peak_vram_bytes:int|null}[]`. Вывод о качестве использует [правила экспериментов](<Альтернативы и эксперименты.md>), а не только демонстрацию нового модуля.

Каждый contract_type получает JSON Schema и валидируемые примеры. Опубликованная схема неизменна. Новые поля получают новую ревизию, потребители объявляют поддержанные версии. Изменение единиц/смысла требует преобразования. Старая строгая схема не считается совместимой с новым полем только из-за его необязательности.

До сквозного запуска нужны примеры: одиночная нота, созвучие, повтор, пауза, удержание через такт, затакт, переменный темп, capo/tuning, not_run, unknown, нерешённая аппликатура. До интеграции MVP — продолжение при смене гитары, loop, uncertain/excluded и повторная доставка пакета. Конфликты ручных редакций проверяются при добавлении редактора после MVP. Проверяются JSON, ссылки на существующие ID и файлы, арифметика высот, монотонность времени и сохранность экспорта.

Для backend существующие схемы не считаются автоматически совместимыми с этими документами. Интеграция потребует согласования снимков результата, маски оценки и результатов тренировки; миграция пользовательских правок и публикации ручных редакций относится к post-MVP. Соседние файлы этим соглашением не изменяются.

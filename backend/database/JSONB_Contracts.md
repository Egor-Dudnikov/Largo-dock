# Largo — Контракты JSONB (MVP)

Python формирует музыкальные документы, браузер — события и отчёты тренировки. Go проверяет структуру, связи и принадлежность данных перед сохранением. Основное описание полей — [ML-соглашение](<../../Обработка звука/local/Предварительное соглашение контрактов MVP.md>).

## Схемы и версии

Новый набор backend-контрактов — [mvp-v2.schema.json](json_schemas/mvp-v2.schema.json). Конкретные структуры выбираются через `#/$defs/<имя>`; те же определения включены в [OpenAPI](../../openapi.yml). Номер набора v2 отличает его от прежних backend-схем. Сами документы используют строковую `schema_version="1.0"`, независимую для каждого `contract_type`.

| Данные | Определение JSON Schema | contract_type |
| --- | --- | --- |
| Содержимое Tab | TabRevisionDocument | TabRevision |
| Анализ аккордов | ChordAnalysisDocument | ChordAnalysis |
| Анализ боя | StrumAnalysisDocument | StrumAnalysis |
| Сессия | TrainingSessionDocument | TrainingSession |
| Отчёт | TrainingReportDocument | TrainingReport |
| Пакет событий | TrainingEventBatch | Без оболочки Document |
| Разбивка по участкам | SegmentResults | Производное представление отчёта |

Неподдерживаемые версии отклоняются. Старые `tab-content-v1`, `tab-tuning-v1`, `training-note-results-v1` и `training-segment-results-v1` остаются схемами прежних данных. Новые документы через них не проверяются; автоматическое преобразование без недостающих сведений запрещено. `artifact-ref-v1.schema.json` остаётся действующим контрактом ссылки.

## Табулатура

`Tab` — оболочка Go с пользовательскими метаданными, `revision_id` и `content:Document<TabRevision>`. В API `schema_version` — строковая версия этого документа; числовой столбец прежней БД не является её копией. `tab_id` не добавляется в неизменяемый музыкальный документ Python.

В `content.data` сохраняются `revision_id`, `parent_revision_id`, `analysis_run_id`, ссылки на источники, `instrument`, `score_snapshot`, `assignments`, `unresolved`, `annotation_snapshot`, `edit_operation_ids`, `content_origin`, `evaluation_mask`, `structural_state`, `review_state`, `validation_ref`.

`score_snapshot` содержит точные дроби Beat, такты с фактической длиной, голоса, ноты, паузы и связи удержаний. `score_note_id` сохраняет UUID исходной ScoreNote. Назначения струн хранятся отдельно: нота без найденного лада остаётся в записи, а причина — в `unresolved`. Обязательных одиночных `role` и числовой `confidence` у ScoreNote нет; исходные роли и оценки доступны через `observation_refs`.

Снимок неизменяемый уже в MVP; редактор и ручные правки — post-MVP. Новая автоматическая генерация получает новую ревизию, предыдущий эталон тренировок сохраняется.

### Инструмент

Единый `Instrument` находится в `content.data.instrument`: `strings[{string_number,open_pitch_midi}]`, обязательные `capo_fret` и `max_fret`. Отдельного `Tab.tuning` в новом API нет. `open_note` вычисляется для отображения.

Струна 1 — самая тонкая. MIDI открытой струны задан без каподастра; лад отсчитывается от каподастра. Go проверяет уникальность номеров, наличие используемых струн и равенство `pitch_midi = open_pitch_midi + capo_fret + fret`, а также `capo_fret + fret <= max_fret`. Отсутствующий предел старого инструмента нельзя выдумывать при переносе данных.

### Аккорды и бой

`ChordAnalysis` и `StrumAnalysis` содержат акустические времена и `Layer<T>`. В снимке используются `annotation_snapshot.chords` и `annotation_snapshot.strums`; музыкальные положения находятся в `score_snapshot.chord_positions` и `strum_positions`.

У StrumEvent свойства `direction`, `muted`, `accented` и `pattern` имеют независимые `state/value/confidence`. Найденный удар с неизвестным направлением сохраняется. `unknown` не заменяется `false` или направлением down. Layer различает `available`, `not_run`, `unsupported`, `failed`; пустой доступный массив не равен незапущенному анализу. Прежних плоских `TabStrum` и `strumming` в новом контракте нет.

### Карта времени и артефакты

`Tab.rhythm_ref` совпадает с `content.data.rhythm_ref` и указывает на неизменяемый Document\<RhythmAnalysis>. Источник синхронизации — выбранные `time_map`, `meter_segments` и покрытие; единого BPM нет. Недоступность пригодной карты блокирует временную оценку с объяснением.

ArtifactRef и публичный Artifact используют `artifact_id`, `artifact_type`, `content_type`; `artifacts.id` хранит UUID и полный Ref; `job_artifacts.id` — тот же UUID опубликованной проекции, `storage.object_key` соответствует object_key. `contract_type` отдельно определяет схему содержимого. Подписанный URL не сохраняется в документе; Go выдаёт его после проверки доступа.

## Сессия и передача результатов

Браузер создаёт `session_id` до передачи данных. В API используется это имя; в БД первичный ключ может оставаться `id` с тем же UUID. Go определяет владельца по токену и проверяет доступ к Tab и ревизии. Клиентский UUID не предоставляет доступ.

TrainingSession закрепляет `tab_id`, `revision_id`, полуоткрытый `range`, `mode`, версии детектора/сопоставления/скоринга, `capabilities`, `policy_ref`, снимок `calibration`, `playback_segments`, `clock_mapping`, время начала и завершения.

- `PUT /training/sessions/{session_id}` регистрирует Document\<TrainingSession>. ID пути и документа совпадают. Повтор того же документа безопасен; другой документ с тем же ID — 409.
- `POST .../{session_id}/batches` передаёт TrainingEventBatch с observation/occurrence/match/property_result. Последовательность едина для сессии, повторы проверяются по содержимому. Ответ BatchReceipt подтверждает непрерывно принятые номера и перечисляет пропуски.
- `POST .../{session_id}/finalize` передаёт финальный снимок сессии, final_sequence_number и Document\<TrainingReport>. Идентичность и настройки совпадают с регистрацией; разрешено дополнить журналы часов/воспроизведения и время завершения. Go проверяет полноту событий, фиксирует окончательный снимок и отчёт атомарно. Повтор возвращает прежний report_id; несовместимый повтор — 409.

До finalize локальный журнал может пополняться. Принятый итоговый снимок неизменяем. Сырое микрофонное аудио не входит в эти запросы.

## Сопоставление и оценка

ExpectedOccurrence представляет конкретное исполнение ожидаемой ноты; повтор в loop получает новый ID. MatchResult связывает его с наблюдениями. Для extra ожидаемая нота может отсутствовать.

`MatchResult.timing_deviation_sec` хранит исправленное время исполнения минус ожидаемое время той же попытки, положительное значение — опоздание. Учитываются `clock_mapping`, калибровка и сегменты воспроизведения. UI переводит секунды в миллисекунды только для отображения. Время завершения распознавания не является временем исполнения.

PropertyResult независимо оценивает `attack`, `pitch`, `hold` и другие разрешённые свойства: `correct`, `error`, `uncertain`, `excluded`, `not_supported`. Ошибки высоты и времени могут присутствовать одновременно. Если измеряется отклонение атаки, `measured_value` берётся из MatchResult по `match_id`, `unit="sec"`. Отсутствие разрешения в evaluation_mask запрещает оценку свойства.

TrainingReport хранит results, aggregates по свойствам, formula_version, input_batch_ids и происхождение отчёта. Go проверяет актуальные результаты с учётом supersedes, маску и возможности детектора, затем пересчитывает:

- `denominator = correct + errors`;
- `accuracy = 100 * correct / denominator`, при нуле — null;
- `candidate_count = correct + errors + uncertain + excluded + unsupported`;
- `coverage = denominator / candidate_count`, при нуле — null.

SegmentResults содержит область и такие же агрегаты, вычисленные из тех же результатов. Единого статуса ноты и конкурирующей формулы по total_notes больше нет. Сравнение и статистика разделяются по ревизии, области, режиму, свойству, версии формулы, политике и сопоставимому покрытию.

## Хранение и переход со старой БД

Целевое хранение: `tabs` — пользовательские метаданные и указатель принятой ревизии, `tab_revisions.content` — Document\<TabRevision>; `training_sessions` — владелец, ID и финальный Document\<TrainingSession>; `training_reports.content` — Document\<TrainingReport>. Принятые пакеты и номера подтверждения сохраняются Go так, чтобы восстанавливать журнал и безопасно повторять передачу. MinIO хранит документы стадий и экспорты по ArtifactRef. Точные индексы и таблицы журналов определяются при миграции.

Для генератора, файлов и ревизий подготовлена миграция 000003, не применённая к БД. Старые Tab v1 читаются по старым схемам, новые ссылаются на tab_revisions. Хранение тренировок пока остаётся прежним и требует отдельной миграции. Нельзя записывать новый отчёт в старое обязательное note_results или подставлять 0 в accuracy NOT NULL. Нужны хранение ревизий/отчётов, снимка сессии и пакетов, а также устранение этих старых ограничений для нового формата. Применённые миграции и старые данные не переписываются.

Общие положительные и отрицательные примеры: [audio-contracts-v2.json](json_schemas/examples/audio-contracts-v2.json); каждый case задаёт definition, valid и payload. Они проверяют форму данных, а не заменяют интеграционные тесты ссылок, SHA-256, CAS и повторной доставки.

До интеграции Go должен проверять не только JSON Schema, но и ссылки между документами, точные дроби и границы тактов, аппликатуру, маску оценки, последовательность событий, формулы и принадлежность данных. Frontend не является доверенной границей проверки.

## Входы генератора, попытки и результат плеера

Дополнены нормативные определения AudioAsset, GenerationConfig, GenerationRequest, SourceAnalysis, GuitarPartSelection, NoteObservationSet, NoteChangeSet, RhythmAnalysis, ValidationReport, ExportBundle, DisplayMapping и их Document-оболочки. contract_type совпадает с названием структуры. Публичный выбор источника не принимается: select сам определяет основную гитару, сохраняет policy_version, primary_candidates и primary_ambiguous. Unknown не считается паузой; длительность не означает музыкальную значимость.

StartCommand, AnalysisEvent, StageDecision и внутренние RunSnapshot/AttemptRegistration/AttemptSnapshot используют тот же набор схем. Перед Celery Go регистрирует попытку, сравнивая expected_previous_attempt_id; дубликат с тем же содержимым безопасен, конфликт — 409. Решение сохраняется с inbox/outbox. Состояние и решения читаются через внутренний сервисный API из OpenAPI.

PlaybackBundle содержит revision, rhythm, display_mapping, audio_items с Document<AudioAsset> и source_part_ids, downloads и available_modes. Экспорты выдаются как Document<ExportBundle>; обязательный MusicXML и mapping должны быть приняты перед готовностью результата. Дополнительный экспорт может быть unsupported/failed с losses. Go проверяет совпадение revision_id, исходника, Ref и хешей между всеми компонентами. GET /documents/{document_id} выдаёт только разрешённые документы с проверенной связью с ресурсом пользователя; большие ModelOutput не входят в этот ответ.

Целевое хранение генератора задаёт 000003: analysis_runs, analysis_stages, analysis_attempts, artifacts, artifact_links, tab_revisions и tabs.current_revision_id. Новые Tab имеют backend schema_version=2 и content=NULL; полная строковая версия музыкального документа остаётся 1.0 в tab_revisions.content. Старые content/tuning остаются для v1. Go возвращает API schema_version из принятого Document, а не из числовой колонки. Неизменяемость ревизий и согласованность полиморфных artifact_links проверяются Go; новые ссылки создаются только на active-файлы. Очистка переводит файл в deleting под той же блокировкой, что проверка/добавление ссылок. Правила удержания — MinIO_Lifecycle.

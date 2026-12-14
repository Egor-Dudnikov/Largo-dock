# Cоглашение контрактов MVP

[Документация Largo](../README.md) / [Обработка звука](README.md)

- [Структуры](#2-общие-структуры)
- [Модули](#5-матрица-входов-и-выходов-модулей)
- [Поля](#6-поля-входных-и-выходных-документов-генератора)
- [Сообщения](#8-go--python-каналы-и-сообщения)
- [Плеер](#9-редактор-публикация-и-плеер)
- [Тренировка](#10-модули-проверки-игры-и-хранение-событий)
- [Эксперименты](#12-эксперименты-версии-и-проверки-реализации)

## 1. Назначение и обозначения

> Область документа — генерация табулатуры и её взаимодействие с Go, редактором, плеером и проверкой игры.

- Поле обязательно, если после имени нет `?`. В типе `T|null` null разрешён, но поле должно присутствовать.
- `UUID` — строка UUID; `UTC` — дата RFC 3339; `Hash` — SHA-256, 64 шестнадцатеричных символа; `Sec` — конечное число секунд.
- `Ref` — ArtifactRef из раздела 2. Ссылка ведёт на конкретный неизменяемый файл, а не на «последнюю версию».
- `EventRef` — `{document_id: UUID, event_id: UUID}`. По типу документа различаются наблюдение модели, нота записи и событие боя.
- `Beat` — сокращённая дробь `{num: int, den: int>0}` в четвертных долях. Восьмая — `{num:1,den:2}`.
- Таблицы документов описывают содержимое `data`. К сохраняемому документу добавляется общая оболочка Document<T\>.
- Карты вида `map<string,Ref>` имеют именованные ключи. Поля конкретной стадии не прячутся в произвольном общем JSON.

Согласованные структуры для Go и API закреплены в [JSON Schema MVP v2](../backend/database/json_schemas/mvp-v2.schema.json) и [OpenAPI](../openapi.yml). Набор backend v2 заменяет прежние плоские форматы; версия каждого Document остаётся строкой `1.0`. Целевое хранение и переход со старой БД описаны в [контрактах JSONB](../backend/database/JSONB_Contracts.md); структуру хранения задают миграции 000002 и 000003.

## 2. Общие структуры

### 2.1. Document<T\> и происхождение

| Поле оболочки    | Тип        | Кто заполняет и для чего                                                    |
| ---------------- | ---------- | --------------------------------------------------------------------------- |
| `contract_type`  | string     | Производитель; например, `NoteObservationSet`, определяет схему data.  |
| `schema_version` | string     | Предлагаемая начальная версия `1.0`, независима для каждого типа документа. |
| `document_id`    | UUID       | Производитель; ID неизменяемого документа.                                  |
| `created_at`     | UTC        | Время создания.                                                             |
| `provenance`     | Provenance | Происхождение данных.                                                       |
| `data`           | T          | Поля соответствующего контракта ниже.                                       |

Provenance содержит producer, implementation_version, code_revision и config_sha256. Версия и хеш фиксируют происхождение без ссылок на рабочие файлы моделей.

`document_id` обозначает документ, `artifact_id` — его физический артефакт. Экспорт или преобразование формата получает другой artifact_id. Изменённый документ получает новый document_id. ID не выводятся из номера элемента массива.

### 2.2. ArtifactRef и адрес файла

| Поле | Тип | Кто использует |
| --- | --- | --- |
| `artifact_id` | UUID | Идентификатор файла. Для готового файла соответствует job_artifacts.id. |
| `document_id` | UUID\|null | ID JSON-документа; null для аудио/массива/экспорта. |
| `artifact_type` | string | Логический тип: source_audio, notes_raw, rhythm, musicxml и т. п. |
| `content_type` | string | Декодер: application/json, audio/wav и т. п. |
| `sha256` | Hash | Проверка содержимого и отпечаток входов стадии. |
| `size_bytes` | int&gt;=0 | Проверка полноты записи. |
| `contract_type` | string\|null | Тип Document для структурированных данных. |
| `schema_version` | string\|null | Версия его схемы, иначе null. |
| `storage` | StorageLocator | Адрес для адаптера хранения; не пользовательский URL. |

StorageLocator: `{backend:local|minio, space:audio|artifacts, object_key:string}`. В baseline файл лежит в `<artifact_root>/<space>/<object_key>`. В MVP space=audio соответствует приватному `largo-{env}-audio`, space=artifacts — `largo-{env}-artifacts`. Окружение задаёт адаптер, а модуль вызывает `store.read(ref)` без разбора bucket или пути.

Для готовых файлов job_artifacts.ref хранит полный ArtifactRef. Тип файла задаёт artifact_type, формат JSON определяет contract_type. Для оригинала Go сохраняет ключ в jobs.audio_object_key.

Ключ исходника — `assets/{asset_id}/original.{ext}`. Итоговые файлы — `jobs/{job_id}/{artifact_id}.{ext}`. Временные URL выдаются отдельно.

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

| Данные | Владелец | Срок жизни |
| --- | --- | --- |
| Job, outbox, inbox | Go, PostgreSQL | По правилам задания |
| Исходный MP3/WAV | Go, MinIO | Пока существует ссылка хотя бы одной Job |
| Очереди, попытки, временные файлы | Python/Celery | До завершения вычислений или очистки после сбоя |
| Принятые файлы | MinIO, метаданные job_artifacts | Пока существует Job |
| Музыкальная версия | Go, tab_revisions.content | Вместе с табулатурой и связанными тренировками |

## 4. Как данные передаются между стадиями

### 4.1. GenerationRequest и конфигурация

StartCommand.request содержит input_asset_ref оригинала и config. В GenerationConfig входят pipeline_profile, input_mode, instrument, required_outputs и limits (max_duration_sec, max_file_bytes). Python настраивает модели, этапы, ресурсы и таймауты самостоятельно. Go выбирает профиль из настроек развёртывания, фиксирует его в jobs.parameters.config и передаёт неизменным при повторе. На первом демонстрационном стенде применяется baseline_solo; для пользовательского MVP — mvp_mix. Профили baseline_solo и mvp_solo используют solo только для разработки и экспериментов; пользователь не выбирает режим. Серверный стенд первоначально использует Standard E, шесть струн, каподастр 0 и 24 лада. Эти значения не ограничивают внутренний Instrument: другой строй и каподастр остаются доступны в локальных настройках. Лимиты для всех профилей включительно — 50 000 000 байт и 420 секунд. В required_outputs обязательны TabRevision, RhythmAnalysis, ValidationReport, MusicXML, DisplayMapping и ExportBundle.

### 4.2. Внутренние данные Python

[Архитектура Python-воркера](Архитектура%20Python-воркера.md) — зависимости этапов, рабочие данные, повторы и проверка результата.

Python выбирает зависимости и порядок выполнения, передаёт временные данные между задачами и ограничивает число повторов. В исследовательском запуске сохраняются промежуточные результаты и связи между ними, полная фактическая конфигурация, версии и SHA-256 весов моделей. Хранилище Go и внешний протокол этих структур не требуют. Правила очистки и сохранения описаны в [архитектуре воркера](Архитектура%20Python-воркера.md#3-ответственность-файлов).


### 4.3. Внутренние структуры и публикуемый снимок

Таблицы §6 описывают рабочие данные Python. Публикуемые документы имеют тот же музыкальный смысл, но только поля, разрешённые backend JSON Schema. Для них нужны отдельные модели сериализации и явный сборщик снимка; прямой экспорт внутреннего объекта не подходит.

| Структура | Только внутри Python | Что передаётся Go |
| --- | --- | --- |
| ScoreNote | observation_refs, generated_note_ref | Нота без этих полей; score_note_id, selected_span, атака и связи удержаний сохраняются. |
| ScoreDraft | selection_ref, note_set_ref, chords_ref, strums_ref, techniques_ref, lyrics_ref, arrangement_ref | score_snapshot без рабочих ссылок; rhythm_ref, ноты, такты и музыкальные позиции сохраняются. |
| RhythmAnalysis | raw_output_ref, anchors_ref | Карта и выбранная гипотеза по схеме RhythmAnalysis. |
| ChordEvent, StrumEvent | observation_refs | События без ссылок на рабочие наблюдения, в том числе в annotation_snapshot. |
| Происхождение | Полная конфигурация, версии и SHA-256 весов, связи входов и выходов | Provenance из §2.1; config_sha256 вычисляется по сохранённой фактической конфигурации. |

Сборщик не изменяет внутренние данные и не перенумеровывает ноты. Публичные ссылки должны вести на сохраняемые документы и файлы, доступные после очистки рабочей папки. Весь итоговый комплект, включая вложенные структуры, проверяется по [JSON Schema](../backend/database/json_schemas/mvp-v2.schema.json). Восстановление связей с наблюдениями требуется только по сохранённым данным исследовательского запуска.

## 5. Матрица входов и выходов модулей

Таблица описывает рабочие структуры Python. В обычном серверном запуске внутренние ссылки, наблюдения, альтернативы ритма и сырые предсказания нужны на время обработки; в исследовательском запуске они сохраняются вместе с результатом. Перед публикацией Python собирает самодостаточный снимок по JSON Schema. В него входят ноты, такты, позиции, аппликатура, аккорды и бой. Связи с рабочими файлами удаляются. Итоговые ссылки перечислены в §8.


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
| `selected_hypothesis_id` | UUID | ID выбранной карты. |
| `hypotheses` | RhythmHypothesis[] | Ровно одна карта для итоговой версии. |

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
| `rhythm_ref` | Ref | Итоговая карта ритма. |
| `instrument` | Instrument | Строй отображаемой табулатуры. |
| `score_snapshot` | Публикуемый ScoreDraft | Самодостаточные ноты/паузы/связи без рабочих полей по §4.3. |
| `assignments`, `unresolved` | Как в FingeringResult | Конкретные позиции и неготовые места. |
| `annotation_snapshot` | `{chords:Layer<ChordEvent>,strums:Layer<StrumEvent>}` | Публикуемые события по §4.3, без повторного запуска анализа. |
| `edit_operation_ids` | UUID[] | Принятые операции. |
| `content_origin` | transcription\|arrangement | Извлечение или создание музыки. |
| `evaluation_mask` | EvaluationPermission[] | Допустимые свойства эталона. |
| `structural_state` | unchecked\|valid\|invalid | Структурные проверки. |
| `review_state` | content_unverified\|needs_review\|reviewed | Содержательная проверка. |
| `validation_ref` | Ref | Отчёт проверок. |

EvaluationPermission: `target:EventRef`, `property:attack|pitch|hold|harmony|strum_direction|muting|accent`, `allowed:bool`, `reason_code:string`. В baseline разрешений нет; отсутствие разрешения равно запрету. Confidence или нажатие «принять» не доказывает правильность всех свойств.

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

DisplayMapping.data: `revision_id:UUID`, `display_artifact_ref:Ref`, `importer:{name:string,version:string}`, `entries:{score_note_id:UUID,external_address:string}[]`.

External_address — адрес, определённый адаптером формата, например track/measure/voice/beat/note. После импорта просмотрщик строит временную таблицу external_address → объект AlphaTab. Устойчивость внутренних ID AlphaTab между разными импортами не предполагается. Отсутствие связи даёт Issue и отключает точную подсветку соответствующего элемента.

MIDI и MusicXML — производные представления. Потерянные в них confidence, источник и внутренние ID остаются в JSON. Неподдержанная техника отмечается в losses, а не исчезает молча.

## 7. Примеры передачи и прохождения полей

Примеры [команд, событий и музыкальных данных](../backend/database/json_schemas/examples/audio-contracts-v2.json) содержат ожидаемый результат проверки valid. Команда `python backend/database/check_contracts.py` проверяет примеры, совпадение общих типов и OpenAPI. Зависимости указаны в файле проверки.

Идентификатор score_note_id связывает ноту в score_snapshot с позицией на грифе, записью DisplayMapping и эталоном тренировки. Если аппликатура неизвестна, нота остаётся в снимке с причиной в unresolved.

## 8. Go ↔ Python: каналы и сообщения

### 8.1. Предлагаемые каналы RabbitMQ

| Отправитель | Exchange / routing key | Содержимое |
| --- | --- | --- |
| Go | audio.commands / generation.start | StartCommand с запросом |
| Python | audio.events / analysis.progress | progress от 0 до 99, необязательный stage для интерфейса |
| Python | audio.events / analysis.completed | tab_ref и artifacts |
| Python | audio.events / analysis.failed | error с code, message и retryable |

### 8.2. Поля сообщений

Каждое сообщение содержит schema_version, job_id, correlation_id и created_at. Команда получает command_id, событие AnalysisEvent — event_id и event_type. Повтор доставки сохраняет идентификатор и содержимое. События имеют взаимоисключающие наборы полей. Первое событие progress содержит 0 и stage=preprocess. Go передаёт этап в Job и SSE. После завершения stage=null. Статус completed соответствует 100% на стороне Go.

### 8.3. Принятие результата

1. Python записывает готовые файлы в приватный бакет. tab_ref указывает на Document&lt;TabRevision&gt;. Массив artifacts включает карту RhythmAnalysis, ValidationReport и обязательные ExportBundle, DisplayMapping, MusicXML (artifact_type=musicxml). Дополнительно передаются файлы плеера по профилю. Ссылки должны разрешаться в этой Job или в её исходник.
2. Go проверяет типы, размер, SHA-256, ключи, обязательные выходы профиля, revision_id, идентификаторы нот, строй и карту времени. При временной недоступности MinIO обработку сообщения можно повторить. Невалидный итог завершает Job ошибкой без публикации частичной табулатуры.
3. Под блокировкой Job Go повторно проверяет статус и event_id. Одна транзакция фиксирует inbox, конечные файлы, Tab, ревизию, current_revision_id и completed. Дубликат или событие для терминальной Job не меняет результат. SSE отправляется после COMMIT.
4. Обработка progress не уменьшает процент и не публикует файлы. Ошибка failed завершает только указанную Job. Python продолжает вычисления самостоятельно, без подтверждений этапов от Go.

### 8.4. Приём команд и восстановление

Go создаёт Job и outbox одной транзакцией. Python подтверждает команду после подтверждённой постановки задач в Celery. Повтор доставки может повторить вычисление. Готовая табулатура сохраняется только один раз. Внутренние очереди Celery отделены от команд и событий.

После исчерпания внутренних повторов Python отправляет failed. Если сообщение не пришло, Go по настраиваемому таймауту завершает зависшую Job. POST /api/v1/jobs/{job_id}/retry создаёт новую Job с parent_job_id и тем же исходником. Генерация начинается с начала. Запоздалое событие старой Job не меняет новую.


## 9. Редактор, публикация и плеер

### 9.1. Предлагаемые операции API

Маршруты редактирования, истории ручных версий и публикации в этой таблице относятся к post-MVP.  Получение результата и PlaybackBundle необходимо уже в MVP. User_id берётся из авторизации Go.

| Операция | Запрос | Ответ и запись |
| --- | --- | --- |
| POST /api/v1/tabs/{tab_id}/edits | RevisionEditBatch | 202: edit_batch_id, job_id; Go сохраняет операции и команду пересчёта через outbox. |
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

### 10.5. Серверный пересчёт и добровольное аудио (после MVP)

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

ExperimentReport.data: `dataset_ref:Ref`, `protocol_ref:Ref`, `config_refs:Ref[]`, `experiment_refs:Ref[]`, `per_item:{item_id:UUID,configuration_id:string,metrics:map<string,number|null>,issues:Issue[]}[]`, `comparisons:{baseline_config:string,candidate_config:string,metric:string,delta:number,ci_low:number|null,ci_high:number|null}[]`, `stage_measurements:{experiment_id:UUID,stage_name:string,cold_start:bool,elapsed_sec:Sec,peak_ram_bytes:int|null,peak_vram_bytes:int|null}[]`. Вывод о качестве использует [правила экспериментов](Альтернативы%20и%20эксперименты.md), а не только демонстрацию нового модуля.

Каждый contract_type получает JSON Schema и валидируемые примеры. Опубликованная схема неизменна. Новые поля получают новую ревизию, потребители объявляют поддержанные версии. Изменение единиц/смысла требует преобразования. Старая строгая схема не считается совместимой с новым полем только из-за его необязательности.

До сквозного запуска нужны примеры: одиночная нота, созвучие, повтор, пауза, удержание через такт, затакт, переменный темп, capo/tuning, not_run, unknown, нерешённая аппликатура. До интеграции MVP — продолжение при смене гитары, loop, uncertain/excluded и повторная доставка пакета. Конфликты ручных редакций проверяются при добавлении редактора после MVP. Проверяются JSON, ссылки на существующие ID и файлы, арифметика высот, монотонность времени и сохранность экспорта.

Миграции 000003–000005 описывают хранение версий, отчётов, пакетов и параметров Job. Пользовательские правки и публикация ручных редакций относятся к post-MVP.

# Largo — решения по проектированию БД

Статус: **рабочий реестр решений**. Решения собраны из проектных обсуждений и уточняются в ходе аудита таблиц.

## Архитектурные принципы
- Go Backend — модульный монолит и владелец бизнес-состояния PostgreSQL.
- Python Worker Runtime не пишет напрямую в PostgreSQL Go Backend.
- PostgreSQL — источник истины бизнес-состояния.
- RabbitMQ — доставка команд и событий; Redis не является ML-очередью.
- MinIO — приватное объектное хранилище исходного аудио, выходных артефактов и аватаров.
- Бинарные файлы не хранятся в PostgreSQL; в БД хранятся object keys и метаданные.
- В MVP загрузка только MP3/WAV; URL/YouTube ingestion — post-MVP.

## Auth и users
- В MVP только email/password; OAuth — post-MVP.
- Email хранится в нормализованном lowercase виде.
- Пароль хранится только как password hash.
- Email подтверждается до доступа к защищённым функциям.
- `email_verified_at` и `status` — разные поля.
- **Согласовано для `users`: `status = 'active'` допустим только при `email_verified_at IS NOT NULL`.** Для `pending_verification` и `deletion_pending` NULL разрешён.
- Verification, email-change и password-reset tokens одноразовые, ограниченные по TTL; в БД хранится только hash.
- Для каждого типа токена допускается не более одного неиспользованного и неотозванного токена на пользователя; новый запрос отзывает предыдущий.
- Email change требует повторной аутентификации; новый адрес становится основным только после подтверждения. `email_change_tokens.new_email` хранится нормализованным (lowercase, без внешних пробелов); Go проверяет доступность адреса при запросе и подтверждении, а UNIQUE на `users.email` защищает от конкурентного занятия адреса.
- Максимум 5 активных refresh sessions на пользователя; Go обеспечивает это транзакционно с блокировкой строки пользователя.
- **Согласовано для `refresh_sessions`:** `revoked_at TIMESTAMPTZ NULL`; `NULL` означает, что сессия не отозвана, ненулевое значение — timestamp отзыва. При logout Go записывает текущее время; при смене пароля Go отзывает все активные сессии.
- **Согласовано для `refresh_sessions`:** `last_used_at TIMESTAMPTZ NULL`; при создании сессии — `NULL`, после успешного использования refresh token Go обновляет timestamp.
- Refresh token rotation в MVP не используется; архитектурный документ синхронизирован с этим решением.
- **Согласовано для `refresh_sessions`: добавить nullable `device_info VARCHAR(255)` с кратким описанием клиента (например, "Chrome / Windows") для будущего списка активных сессий.** Поле не содержит токенов, секретов или полного содержимого credentials. Go формирует краткое значение из доступной информации о клиенте; NULL допустим, если определить устройство/браузер не удалось.
- **Решение пользователя:** IP-адреса refresh-сессий в MVP не храним; поле `ip_address` не добавляем.
- **Согласовано для `refresh_sessions`:** `token_hash BYTEA NOT NULL UNIQUE` с `CHECK (octet_length(token_hash) = 32)`. Go сохраняет бинарный SHA-256-хэш refresh token (32 байта), а не текстовое представление.
- **Согласовано для `refresh_sessions`:** `expires_at` обязан быть позже `created_at` (`CHECK (expires_at > created_at)`). Go задаёт срок действия через конфигурационный TTL; SQL уже содержит это ограничение.
- **Согласовано для `refresh_sessions`:** `created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()`; PostgreSQL автоматически устанавливает время создания, Go обычно не передаёт значение этого поля.

- **Согласовано для `refresh_sessions`:** `user_id UUID NOT NULL` с FK на `users(id)` и `ON DELETE CASCADE`. Go задаёт владельца при создании сессии; удаление пользователя автоматически удаляет его refresh-сессии.

- **Согласовано для `refresh_sessions`:** `id UUID PRIMARY KEY DEFAULT gen_random_uuid()`; PostgreSQL генерирует UUID по умолчанию, поэтому Go обычно не передаёт `id` при создании сессии.

- **Согласовано для `refresh_sessions`:** индекс `idx_refresh_sessions_user` по `user_id` сохраняется для получения всех сессий пользователя, отображения списка устройств и отзыва сессий.
- **Согласовано для `refresh_sessions`:** индекс `idx_refresh_sessions_expires` по `expires_at` сохраняется для поиска и фоновой очистки истёкших записей по всей таблице, включая отозванные сессии; частичный индекс активных сессий его не заменяет.
- **Согласовано для `refresh_sessions`:** частичный составной индекс `idx_refresh_sessions_active` по `(user_id, expires_at) WHERE revoked_at IS NULL` сохраняется для выборки и подсчёта неотозванных сессий пользователя и проверки лимита в 5 активных сессий. Просроченные, но неотозванные записи остаются в индексе; динамическое условие `expires_at > NOW()` в предикат индекса не включается.
- **Согласовано для `refresh_sessions`:** внешний ключ `user_id → users.id` использует `ON DELETE CASCADE`; при удалении аккаунта его refresh-сессии удаляются автоматически.

- **Согласовано для `email_verification_tokens`:** `id UUID PRIMARY KEY DEFAULT gen_random_uuid()`; PostgreSQL генерирует UUID по умолчанию, поэтому Go обычно не передаёт `id` при создании токена.
- **Согласовано для `email_verification_tokens`:** `user_id UUID NOT NULL` с FK на `users(id) ON DELETE CASCADE`; каждый токен принадлежит одному пользователю, а при удалении аккаунта его токены удаляются автоматически.
- **Согласовано для `email_verification_tokens`:** `token_hash VARCHAR(255) NOT NULL UNIQUE`; Go генерирует случайный исходный токен, сохраняет только его криптографический хэш, а UNIQUE гарантирует уникальность хэша.
- **Согласовано для `email_verification_tokens`:** `expires_at TIMESTAMPTZ NOT NULL`; Go рассчитывает срок действия по настроенному TTL, PostgreSQL хранит timestamp с часовым поясом. Сохраняется `CHECK (expires_at > created_at)`.
- **Согласовано для `email_verification_tokens`:** `used_at TIMESTAMPTZ NULL`; NULL означает, что токен не использован. При успешном подтверждении Go записывает время использования в одной транзакции с обновлением `users.email_verified_at`.
- **Согласовано для `email_verification_tokens`:** `revoked_at TIMESTAMPTZ NULL`; NULL означает, что токен не отозван. Go устанавливает timestamp при выпуске нового токена взамен предыдущего.
- **Согласовано для `email_verification_tokens`:** `created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()`; PostgreSQL автоматически задаёт время создания, Go обычно не передаёт это поле.

## Jobs и генерация
- Каждая попытка генерации — отдельная Job.
- Retry создаёт новую Job; предыдущая сохраняется.
- Новая Job ссылается на предыдущую через `parent_job_id` и может повторно использовать тот же исходный MinIO object.
- Одна Job создаёт не более одной итоговой Tab (1:0..1).
- Go владеет состоянием Job; Python присылает события, Go валидирует и сохраняет их.
- Job и Outbox event создаются в одной транзакции.
- Python сохраняет выходные файлы в MinIO; метаданные этих файлов учитываются в `job_artifacts`.
- `job_artifacts` входит в MVP и связана с jobs отношением 1:N.
- `job_artifacts.object_key` глобально уникален в таблице; `size_bytes` должен быть больше нуля.
- Для `job_artifacts` оставлен составной индекс `(job_id, created_at)`; отдельный индекс только по `job_id` не нужен, так как он дублирует левый префикс составного индекса.
- Удаление Job каскадно удаляет metadata артефактов в PostgreSQL, но MinIO objects должны очищаться отдельным workflow до удаления записей.

## Надёжность сообщений
- Используются transactional Outbox и idempotent Inbox.
- RabbitMQ обеспечивает at-least-once delivery; повторная обработка должна быть безопасной.
- Outbox publisher делает claim через `FOR UPDATE SKIP LOCKED`, отправляет сообщение вне транзакции и отмечает published после publisher confirm.
- Отметка `published_at` выполняется только при условии, что lease всё ещё принадлежит текущему publisher; `locked_by` должен однозначно идентифицировать конкретный экземпляр/захват, чтобы устаревший publisher не мог подтвердить событие после передачи lease другому экземпляру.
- Outbox pending index: `(next_attempt_at, created_at) WHERE published_at IS NULL`; `payload` — JSON object, `attempts >= 0`, `locked_by` и `locked_until` должны быть заполнены парно.
- Inbox insert, Job update и создание Tab для completed выполняются в одной PostgreSQL-транзакции; ACK — после COMMIT.
- Inbox deduplication key: `(consumer_name, event_id)`; `consumer_name` — стабильная идентичность логического обработчика, общая для всех реплик, не hostname/PID/имя экземпляра.
- Python сохраняет исходный `event_id` при повторной публикации.
- Inbox events хранятся 90 дней, затем очищаются автоматически.

## Tabs, Library и Training
- Tab принадлежит пользователю через цепочку `tabs → jobs → users`; отдельный `user_id` в tabs не добавляется.
- **Согласовано при аудите `tabs`:** `job_id UUID NOT NULL UNIQUE` с FK на `jobs(id) ON DELETE CASCADE`; одна Job создаёт не более одной Tab, удаление Job удаляет её Tab.
- **Согласовано при аудите `tabs`:** `content` использует Tab Content v1 (`json_schemas/tab-content-v1.schema.json`), а `tuning` — Tuning v1 (`json_schemas/tab-tuning-v1.schema.json`). Корень content содержит `schema_version`, `time_signature`, `measures`; такты содержат `notes`, `chords`, `strumming`. Позиции и длительности измеряются в четвертных долях. `content.schema_version` обязан совпадать с колонкой. Строй содержит открытые MIDI pitch струн и capo; Go проверяет уникальность номеров струн и соответствие нот строю.
- **Согласовано при аудите `tabs`:** `created_at` и `updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()`; PostgreSQL задаёт время создания, триггер обновляет updated_at при UPDATE.
- Отдельный индекс по `tabs.job_id` не нужен: UNIQUE constraint уже создаёт индекс.
- В MVP Tabs доступны для просмотра и тренировок; редактирование — post-MVP.
- JSONB используется для содержимого Tab и подробных результатов тренировки.
- Training results хранятся в `training_sessions`; отдельная `training_events` не создаётся в MVP.
- **Согласовано при аудите `training_sessions`:** `accuracy NUMERIC(5,2)` в диапазоне 0–100; `duration_sec > 0`; `schema_version > 0` с DEFAULT 1.
- **Согласовано при аудите `training_sessions`:** `note_results` использует Training Note Results v1, `segment_results` — Training Segment Results v1; оба payload — JSON-массивы. `note_id` ссылается на ID ноты в Tab. Для пропущенной ноты played-поля и отклонения равны NULL; знаковые отклонения считаются как played minus expected. Сегменты содержат непрерывные диапазоны тактов и счётчики статусов. Go валидирует JSON Schema и семантические ограничения.
- Удаление пользователя или Tab каскадно удаляет связанные TrainingSession; Go дополнительно проверяет, что Tab принадлежит указанному пользователю.
- TrainingSession содержит подробные `note_results` и опциональные `segment_results` в JSONB. `accuracy = correct_count / total_notes * 100`; Go рассчитывает общую точность по всем нотам и не доверяет агрегату от клиента.
- Папки и Tabs связаны M:N через `folder_tabs`.
- `folders.name` ограничено 100 символами, не может быть пустым или состоять только из пробелов; уникальность действует в пределах пользователя через `(user_id, name)`. **Согласовано:** уникальность имён папок регистрозависимая: `Rock`, `rock` и `ROCK` — разные имена. Используется обычный `UNIQUE (user_id, name)` без нормализации регистра.
- Удаление папки удаляет только связи, а не сами Tabs.
- Go проверяет, что Tab и Folder принадлежат одному пользователю перед созданием связи; FK обеспечивают существование обеих сущностей, а PK `(folder_id, tab_id)` исключает повторную связь.
- Go проверяет, что Tab принадлежит указанному пользователю при сохранении TrainingSession.

## Логи и аудит
- Отдельная таблица `security_audit_events` не создаётся в MVP.
- Технические ошибки и события инфраструктуры фиксируются структурированными логами.
- Секреты, пароли и токены не попадают в логи.

## Удаление аккаунта и retention
- Выбрано полное физическое удаление аккаунта, не анонимизация.
- При запросе аккаунт переводится в `deletion_pending`; новые операции запрещаются, refresh sessions отзываются.
- MinIO объекты удаляются до физического удаления пользователя из PostgreSQL.
- Удаление MinIO идемпотентно: отсутствие объекта считается успешным результатом.
- Процесс повторяется после временных ошибок; запись пользователя сохраняется до завершения очистки файлов.
- Для восстановления старых backup используется независимый deletion ledger, не откатываемый вместе с основной PostgreSQL.
- Ledger должен быть записан до или атомарно с фиксацией deletion intent; нужен reconciliation для частично завершённых операций.
- После восстановления backup deletion ledger применяется до открытия сервиса.
- Резервные копии хранятся 30 дней; Inbox events — 90 дней.
- Срок хранения ledger должен покрывать срок жизни всех backup, способных воскресить данные.

## Структура схемы
Целевая модель содержит 14 таблиц:
`users`, `profiles`, `refresh_sessions`, `email_verification_tokens`, `email_change_tokens`, `password_reset_tokens`, `jobs`, `job_artifacts`, `outbox_events`, `inbox_events`, `tabs`, `folders`, `folder_tabs`, `training_sessions`.

## MinIO object lifecycle
- Используются три приватных environment-specific buckets: `largo-{env}-audio`, `largo-{env}-artifacts`, `largo-{env}-avatars`.
- Original audio, Job artifacts и avatars не имеют age-based expiry; объекты сохраняются до явного удаления последней ссылки/ресурса или удаления аккаунта.
- Failed Jobs сохраняют исходное аудио для retry. Несколько Jobs могут ссылаться на один `audio_object_key`; удалять его можно только при отсутствии оставшихся ссылок.
- Удаление Job и замена аватара создают durable cleanup Outbox event с immutable object keys; cleanup выполняется идемпотентно и повторяется при временных ошибках.
- Incomplete multipart uploads и временные объекты в зарезервированном `tmp/` prefix очищаются через 1 день. Orphan reconciler удаляет объекты без DB-ссылок только после grace period 24 часа.
- Object keys генерируются сервером, неизменяемы и не содержат PII. Public access и object versioning отключены. Presigned GET URL выдаётся Go после ownership check и действует 5 минут.
- Account deletion сохраняет дедуплицированные ключи в независимом deletion ledger до MinIO cleanup; tombstones хранятся минимум 90 дней при 30-дневном сроке PostgreSQL backup.
- После восстановления backup deletion ledger повторно применяется до открытия трафика.
- Полная процедура и backup/reconciliation runbook: `MinIO_Lifecycle.md`.

## Открытые вопросы
- Поддержка следующих версий JSONB-контрактов при изменении форматов; v1 для MVP зафиксирована в `JSONB_Contracts.md` и `json_schemas/`.
- Точный контракт событий Python ↔ Go и список типов артефактов.

- Точная целевая major-версия PostgreSQL (DDL требует PostgreSQL 13+).
- Runtime-проверка миграций на чистой БД, повторном развёртывании и disposable down.

## Profile display name
- **Согласовано:** перед сохранением Go удаляет пробелы в начале и конце `display_name` (TRIM).
- Внутренние пробелы разрешены.
- Имя из одних пробелов отклоняется.
- PostgreSQL дополнительно запрещает внешние пробелы CHECK-ограничением, чтобы правило соблюдалось независимо от пути записи.


## Миграции PostgreSQL
- Для SQL-миграций выбран **golang-migrate**: файловые пары `up/down`, упорядоченная нумерация и отдельный deploy step.
- Начальная схема оформлена как `backend/database/migrations/000001_init.up.sql`; откат — `000001_init.down.sql`.
- Начальная миграция создаёт согласованную схему целиком: 14 таблиц, ENUM-типы, функцию `set_updated_at()`, триггеры, индексы, FK, UNIQUE и CHECK constraints.
- PostgreSQL 13+ — минимальное требование из-за встроенной `gen_random_uuid()`; точная major-версия для production пока не закреплена.
- Применённые миграции неизменяемы; последующие изменения оформляются новыми номерами. Миграции выполняются единственным deploy job до запуска приложения, не каждой репликой API.
- Проверка на реальном PostgreSQL, повторный deploy и down на disposable БД ещё не выполнены.

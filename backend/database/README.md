# PostgreSQL database design — Largo MVP

Эта папка содержит проектную документацию схемы PostgreSQL для MVP Largo.

## Документы
- [DB_Design_Audit.md](./DB_Design_Audit.md) — последовательный аудит таблиц, полей, ограничений, индексов и связей.
- [DB_Design_Decisions.md](./DB_Design_Decisions.md) — реестр согласованных решений и открытых вопросов.
- [JSONB_Contracts.md](./JSONB_Contracts.md) — описание версионированных JSONB-контрактов.
- [MinIO_Lifecycle.md](./MinIO_Lifecycle.md) — хранение, доступ, cleanup, orphan reconciliation и восстановление объектов.
- [json_schemas/](./json_schemas/) — JSON Schema v1 для Tab content, tuning и результатов тренировки.
- [../001init.sql](../001init.sql) — согласованный исходный PostgreSQL DDL (reference snapshot).
- [migrations/](./migrations/) — SQL-миграции golang-migrate и правила их эксплуатации.

## Порядок работы
1. Проверить каждую из 14 таблиц и отметить результат в аудите.
2. Зафиксировать JSONB-контракты и сквозные правила целостности (контракты v1 подготовлены).
3. Сверить DBML и DDL с актуальной архитектурой Go Backend.
4. Подготовить и поддерживать миграции golang-migrate.
5. Проверить применение на чистой БД, повторный deploy и откат на disposable БД.

Аудит 14 таблиц и согласование DDL завершены. Начальная миграция создана; её runtime-проверка на PostgreSQL ещё не выполнена. DBML/DDL drift check и чистый deploy остаются обязательными перед production.

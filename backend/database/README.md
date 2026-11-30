# PostgreSQL database design — Largo MVP

Эта папка содержит проектную документацию схемы PostgreSQL для MVP Largo.

## Документы
- [DB_Design_Audit.md](./DB_Design_Audit.md) — последовательный аудит таблиц, полей, ограничений, индексов и связей.
- [DB_Design_Decisions.md](./DB_Design_Decisions.md) — реестр согласованных решений и открытых вопросов.
- [JSONB_Contracts.md](./JSONB_Contracts.md) — описание версионированных JSONB-контрактов.
- [MinIO_Lifecycle.md](./MinIO_Lifecycle.md) — хранение, доступ, cleanup, orphan reconciliation и восстановление объектов.
- [json_schemas/](./json_schemas/) — JSON Schema v1 для Tab content, tuning и результатов тренировки.
- [dbdiagram.dbml](./dbdiagram.dbml) — итоговая DBML-модель; будет добавлена после завершения аудита.
- [schema.sql](./schema.sql) — PostgreSQL DDL; будет добавлен после завершения аудита.
- [migrations/](./migrations/) — миграции для развёртывания; будут подготовлены после утверждения DDL.

## Порядок работы
1. Проверить каждую из 14 таблиц и отметить результат в аудите.
2. Зафиксировать JSONB-контракты и сквозные правила целостности (контракты v1 подготовлены).
3. Сверить DBML и DDL с актуальной архитектурой Go Backend.
4. Подготовить миграции и проверить их на чистой БД.

До завершения аудита DBML, DDL и миграции не считаются финальными. Решения, требующие выбора пользователя, не фиксируются как утверждённые без явного согласования.

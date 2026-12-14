# Бэкенд и хранение данных

[Документация](../README.md) · [Обработка звука](../Обработка%20звука/README.md)

## Запросы и задания

1. [Архитектура Go](Go_Backend_Architecture.md) описывает компоненты сервера и их зависимости.
2. [OpenAPI](../openapi.yml) задаёт маршруты и форматы HTTP. [Сценарий генерации](Go_Backend_Architecture.md#7-сценарий-генерации-табулатуры) связывает загрузку аудио с получением результата.
3. [Контракты MVP](../Обработка%20звука/Предварительное%20соглашение%20контрактов%20MVP.md) описывают сообщения Go и Python. За [повторы вычислений](../Обработка%20звука/Архитектура%20Python-воркера.md#7-что-делать-при-ошибке) отвечает Python/Celery.

## PostgreSQL и MinIO

| Задача | Материалы |
| --- | --- |
| Найти таблицы и связи | [Модель DBML](data_scheme) · [Правила БД](database/db_rules.md) |
| Подготовить базу | [Порядок применения и отката миграций](database/migrations/README.md) |
| Сохранить результат | [Контракты JSONB](database/JSONB_Contracts.md) · [Жизненный цикл файлов в MinIO](database/MinIO_Lifecycle.md) |
| Проверить формат данных | [Схема MVP](database/json_schemas/mvp-v2.schema.json) · [Примеры](database/json_schemas/examples/audio-contracts-v2.json) · [Проверка контрактов](database/check_contracts.py) |
| Проверить ограничения в SQL | [Задания](database/check_job.sql) · [Контракты v2](database/check_v2.sql) |

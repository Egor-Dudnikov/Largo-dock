# Largo-dock

Документация платформы Largo — изучение игры на гитаре с цифровым транскрибингом.

## Scope MVP

- Регистрация и вход только по email/password (без OAuth).
- Генерация табулатуры из загружаемых файлов MP3/WAV (YouTube и URL — post-MVP).
- Интерактивное воспроизведение и изучение, библиотека табулатур, профиль.
- Без подписок, тарифов, платежей и продуктовых лимитов; без административной панели.

## Ключевые архитектурные решения

Go Backend (модульный монолит) владеет состоянием Job в PostgreSQL; Python-runtime — Celery + RabbitMQ, события Python → Go; MinIO — объектное хранилище; Redis — только кэш; SSE для событий Job; Job 1 : 0..1 Tab.

Актуальная архитектура backend — `backend/Go_Backend_Architecture.md`; результаты аудита — `backend/Documentation_Audit.md`.

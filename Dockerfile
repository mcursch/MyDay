FROM node:22-bookworm-slim AS frontend
WORKDIR /src
COPY MyDay/package.json MyDay/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY MyDay/index.html MyDay/tsconfig*.json MyDay/vite.config.ts ./
COPY MyDay/src ./src
COPY MyDay/public ./public
COPY MyDay/widget ./widget
RUN npm run build

FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 MYDAY_DB=/data/myday.db MYDAY_STATIC_DIR=/app/dist
WORKDIR /app
COPY api/pyproject.toml ./api/
COPY api/myday ./api/myday
RUN pip install --no-cache-dir ./api && mkdir -p /data && chown 10001:10001 /data
COPY --from=frontend /src/dist ./dist
USER 10001:10001
EXPOSE 8000
CMD ["uvicorn", "myday.main:app", "--host", "0.0.0.0", "--port", "8000"]

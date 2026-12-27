FROM python:3.13-slim
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PYTHONPATH=/app/src
COPY requirements.lock .
RUN pip install --timeout 120 --no-cache-dir --require-hashes -r requirements.lock && mkdir /state && chown 65534:65534 /state
COPY src/sausage_bot/ src/sausage_bot/
USER 65534:65534
ENTRYPOINT ["python","-m","sausage_bot.main"]

FROM python:3.13-alpine
RUN pip install --no-cache-dir gunicorn==27.0.1
COPY gateway.py /srv/gateway.py
WORKDIR /srv
USER 65534
ENTRYPOINT ["gunicorn","--no-control-socket","--bind","0.0.0.0:8443","--certfile","/run/secrets/tls.crt","--keyfile","/run/secrets/tls.key","--workers","2","--threads","3","--timeout","25","gateway:app"]

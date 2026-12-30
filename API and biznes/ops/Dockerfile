FROM postgres:18-alpine
RUN apk add --no-cache age curl openssl
COPY worker.sh /opt/worker.sh
RUN sed -i 's/\r$//' /opt/worker.sh
USER postgres
ENTRYPOINT ["sh","/opt/worker.sh"]

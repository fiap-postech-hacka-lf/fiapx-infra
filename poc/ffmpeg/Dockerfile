# Mesma base que o Processador vai usar na F5 (F3-j).
FROM eclipse-temurin:21-jre-noble
RUN apt-get update \
  && apt-get install -y --no-install-recommends ffmpeg zip time \
  && rm -rf /var/lib/apt/lists/*
COPY --chmod=0755 medir.sh /usr/local/bin/medir.sh
RUN mkdir /dados && chown 10001:10001 /dados
USER 10001:10001
WORKDIR /dados
ENTRYPOINT ["/usr/local/bin/medir.sh"]

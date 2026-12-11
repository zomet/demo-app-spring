FROM maven:3.9-eclipse-temurin-21 AS build

WORKDIR /build
COPY pom.xml .
COPY src ./src

RUN --mount=type=cache,target=/root/.m2 mvn --batch-mode --no-transfer-progress clean verify

FROM eclipse-temurin:21-jre-noble as runtime

WORKDIR /app
RUN mkdir -p /app/tmp \
    && chown 10001:10001 /app/tmp \
    && chmod 0700 /app/tmp

COPY --from=build --chown=10001:10001 /build/target/app.jar /app/app.jar

USER 10001:10001
VOLUME /app/tmp
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
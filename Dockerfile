# syntax=docker/dockerfile:1
# ---- build ----
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /src
COPY . .
RUN --mount=type=cache,target=/root/.m2 \
    --mount=type=secret,id=gh_token,required=true \
    GITHUB_ACTOR=docker GITHUB_TOKEN="$(cat /run/secrets/gh_token)" \
    mvn -B -q -C -s .mvn/ci-settings.xml -DskipTests package

# ---- runtime ----
FROM eclipse-temurin:21-jre
RUN useradd --system --uid 10001 app
WORKDIR /app
RUN mkdir logs && chown 10001:10001 logs
COPY --from=build /src/core/target/*.jar app.jar
USER 10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/app.jar"]

# syntax=docker/dockerfile:1

# Build the Spring Boot application with the same Java major version as the project.
FROM eclipse-temurin:25-jdk AS build

WORKDIR /workspace

# The repository uses a script-only Maven Wrapper, so curl and unzip are required
# for downloading the pinned Maven distribution inside the build container.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl unzip \
    && rm -rf /var/lib/apt/lists/*

# Copy build descriptors first so Maven dependencies can be cached between builds.
COPY .mvn/ .mvn/
COPY mvnw pom.xml ./
RUN chmod +x ./mvnw \
    && ./mvnw -B -ntp dependency:go-offline

COPY src/ src/

# Tests are run separately against the dedicated ludostep_test database.
RUN ./mvnw -B -ntp -DskipTests package \
    && JAR_PATH="$(find target -maxdepth 1 -type f -name '*.jar' ! -name '*.original' -print -quit)" \
    && test -n "$JAR_PATH" \
    && cp "$JAR_PATH" /workspace/app.jar

# Runtime image: JRE only, curl for the container health check, and a non-root user.
FROM eclipse-temurin:25-jre AS runtime

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /app /var/lib/ludostep/avatars \
    && chown -R 10001:10001 /app /var/lib/ludostep

WORKDIR /app
COPY --from=build --chown=10001:10001 /workspace/app.jar /app/app.jar

ENV HOME=/var/lib/ludostep \
    LUDOSTEP_AVATAR_STORAGE_DIR=/var/lib/ludostep/avatars \
    JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75.0 -XX:+ExitOnOutOfMemoryError"

EXPOSE 8080

# The endpoint is already public in SecurityConfig and returns the CSRF token.
HEALTHCHECK --interval=30s --timeout=5s --start-period=90s --retries=3 \
    CMD curl --fail --silent --show-error http://127.0.0.1:8080/api/users/csrf --output /dev/null || exit 1

USER 10001:10001
ENTRYPOINT ["java", "-jar", "/app/app.jar"]

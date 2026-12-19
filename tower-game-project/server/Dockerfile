# Build with Maven, run on a slim JRE (same setup as Vampire Raiders)
FROM maven:3.9-eclipse-temurin-25 AS builder
WORKDIR /app
COPY pom.xml .
RUN mvn -q -B dependency:go-offline
COPY src ./src
RUN mvn -q -B package -DskipTests

FROM eclipse-temurin:25-jre
WORKDIR /app
COPY --from=builder /app/target/tower-server.jar .
EXPOSE 7777
CMD ["java", "-Xmx512m", "-jar", "tower-server.jar"]

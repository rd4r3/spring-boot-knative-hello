FROM alpine:latest
RUN apk --no-cache add libc6-compat
COPY target/hello-world-spring-boot /app/hello-world
EXPOSE 8080
ENTRYPOINT ["/app/hello-world"]

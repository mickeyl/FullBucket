FROM python:3.13-slim-bookworm
RUN apt-get update && apt-get install -y --no-install-recommends libarchive-tools ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY Scripts/audit_packages.py Scripts/monitor.py ./
USER 65534:65534
ENTRYPOINT ["python", "-Bu", "monitor.py"]
CMD ["serve"]

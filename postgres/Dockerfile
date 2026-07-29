FROM flyio/postgres-flex:18.1

RUN apt-get update -qq && \
    apt-get install -y --no-install-recommends postgresql-18-pgvector && \
    rm -rf /var/lib/apt/lists/*

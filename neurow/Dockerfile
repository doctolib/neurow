ARG BUILDER_IMAGE=elixir
ARG VERSION=1.20.5-otp-29-slim@sha256:88ed0635dc7159f4429349e4b941f06df01deb3e998d75f30386594f2ec19d3b
# Release bundles ERTS, so plain Debian is enough
ARG RUNNER_IMAGE=debian
ARG RUNNER_VERSION=trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

FROM ${BUILDER_IMAGE}:${VERSION} AS builder

RUN apt-get update \
  && apt-get install -y --no-install-recommends git build-essential ca-certificates \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

RUN mkdir /app
WORKDIR /app
ENV MIX_ENV=prod

RUN mix local.hex --force

COPY mix.exs mix.lock /app/
RUN mix deps.get \
  && mix deps.compile

COPY config /app/config/
COPY lib /app/lib/

ARG GIT_COMMIT_SHA1=no_commit
RUN mix release

FROM ${RUNNER_IMAGE}:${RUNNER_VERSION}

# ERTS runtime libs, libstdc++6 for jiffy
RUN apt-get update \
  && apt-get upgrade -y \
  && apt-get install -y --no-install-recommends ca-certificates curl dnsutils libsctp1 libssl3t64 libstdc++6 libtinfo6 \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

RUN mkdir /app
WORKDIR /app

COPY start.sh iex.sh /
COPY --from=builder /app/_build/prod/rel/neurow /app/

ENV LANG=C.UTF-8
ENV RELEASE_TMP=/tmp/
ENV RELEASE_COOKIE=changme

CMD ["/start.sh" ]

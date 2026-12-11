ARG RUBY_VERSION=4.0.10

FROM ruby:${RUBY_VERSION}-slim-trixie AS builder

ENV RACK_ENV=production

WORKDIR /app

RUN apt-get update && \
    apt-get install -y build-essential && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

COPY Gemfile Gemfile.lock /app/

RUN bundle config set --local jobs 2 && \
    bundle config set --global frozen 'true' && \
    bundle config set --local without 'development test' && \
    bundle install && \
    rm -rf /usr/local/bundle/cache/*.gem && \
    find /usr/local/bundle/gems/ -name "*.c" -delete && \
    find /usr/local/bundle/gems/ -name "*.o" -delete

# Collect shared libraries used by Ruby and its native extensions.
# The distroless image supplies glibc and its dynamic loader.
RUN mkdir -p /runtime-libs && \
    { ldd /usr/local/bin/ruby && \
      find /usr/local/lib /usr/local/bundle -type f -name '*.so*' -exec ldd {} +; } > /tmp/ruby-ldd && \
    awk '/=> not found/ { missing = 1; print > "/dev/stderr" } \
         /=> \// && $1 !~ /^lib(c|m|dl|pthread|rt|resolv|util|anl|gcc_s|stdc\+\+)\.so\./ { print $3 } \
         END { exit missing }' /tmp/ruby-ldd > /tmp/ruby-libs && \
    sort -u /tmp/ruby-libs | xargs -r -I '{}' cp -L '{}' /runtime-libs/

FROM gcr.io/distroless/cc-debian13:nonroot

ENV RACK_ENV=production \
    GEM_HOME=/usr/local/bundle \
    BUNDLE_APP_CONFIG=/usr/local/bundle \
    LD_LIBRARY_PATH=/usr/local/lib \
    PATH=/usr/local/bundle/bin:/usr/local/bin:/usr/bin:/bin

WORKDIR /app

COPY --from=builder /usr/local/bin/ruby /usr/local/bin/bundle /usr/local/bin/
COPY --from=builder /usr/local/lib/ruby /usr/local/lib/ruby
COPY --from=builder /runtime-libs/ /usr/local/lib/
COPY --from=builder /usr/local/bundle /usr/local/bundle

COPY Gemfile Gemfile.lock VERSION app.rb config.ru ./
COPY config/ ./config/
COPY lib/ ./lib/

CMD ["/usr/local/bin/ruby", "/usr/local/bin/bundle", "exec", "ruby", "/usr/local/bundle/bin/puma", "-C", "config/puma.rb"]

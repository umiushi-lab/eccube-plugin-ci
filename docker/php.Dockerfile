# EC-CUBE のインストールとプラグインのテストを回すための PHP(CLI だけ)
ARG PHP=8.3
FROM php:${PHP}-cli

RUN apt-get update \
 && apt-get install -y --no-install-recommends git unzip libicu-dev libzip-dev libpng-dev libjpeg-dev libfreetype6-dev libpq-dev \
 && docker-php-ext-configure gd --with-freetype --with-jpeg \
 && docker-php-ext-install -j"$(nproc)" intl zip gd pdo_mysql pdo_pgsql opcache \
 && rm -rf /var/lib/apt/lists/*

COPY --from=composer:2 /usr/bin/composer /usr/bin/composer
RUN echo 'memory_limit=-1' > /usr/local/etc/php/conf.d/zz-ci.ini

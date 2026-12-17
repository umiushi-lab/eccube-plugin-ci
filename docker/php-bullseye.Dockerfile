# PHP 7.4(EC-CUBE 4.1 用)。php:7.4-cli の土台は Debian 11(bullseye)で、サポートが終わって
# deb.debian.org からパッケージが消えはじめたので、apt の取得先を archive.debian.org に向ける
ARG PHP=7.4
FROM php:${PHP}-cli

RUN sed -i -e 's|http://deb.debian.org/debian-security|http://archive.debian.org/debian-security|' \
           -e 's|http://deb.debian.org/debian|http://archive.debian.org/debian|' \
           -e '/bullseye-updates/d' /etc/apt/sources.list \
 && echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99archive \
 && apt-get update \
 && apt-get install -y --no-install-recommends git unzip libicu-dev libzip-dev libpng-dev libjpeg-dev libfreetype6-dev libpq-dev \
 && docker-php-ext-configure gd --with-freetype --with-jpeg \
 && docker-php-ext-install -j"$(nproc)" intl zip gd pdo_mysql pdo_pgsql opcache \
 && rm -rf /var/lib/apt/lists/*

# EC-CUBE 4.1 の composer.lock にある古い symfony/flex は、Composer 2.3 からは読めないので 2.2(LTS)を使う
COPY --from=composer:2.2 /usr/bin/composer /usr/bin/composer
RUN echo 'memory_limit=-1' > /usr/local/etc/php/conf.d/zz-ci.ini

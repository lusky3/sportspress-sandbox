FROM wordpress:7.2.0-php8.5-fpm-alpine

# PIE (PHP Installer for Extensions) replaces pecl, which PHP 8.6+ images no longer ship
COPY --from=ghcr.io/php/pie:1.6.0-bin /pie /usr/bin/pie

# Install MariaDB, wp-cli, nginx, and supervisord for process management
RUN apk add --no-cache \
    wget \
    mariadb \
    mariadb-client \
    nginx \
    supervisor \
    bash \
    git \
    composer \
    $PHPIZE_DEPS \
    linux-headers \
    && pie install xdebug/xdebug \
    && apk del $PHPIZE_DEPS linux-headers

# Install wp-cli, pinned to 2.12.0 (the builds repo commit that published it). WP-CLI 3.x runs
# some commands in an admin context, where the WooCommerce and SportsPress activation
# redirects make them exit 0 without doing anything (e.g. the Rookie theme never installs).
RUN wget --max-redirect=0 https://raw.githubusercontent.com/wp-cli/builds/05989a431e982caf17cd94508ff9b4c5fb12ae44/phar/wp-cli.phar \
    && chmod +x wp-cli.phar \
    && mv wp-cli.phar /usr/local/bin/wp

# Install unzip for plugin extraction
RUN apk add --no-cache unzip

# Configure MariaDB with performance optimizations
RUN mkdir -p /run/mysqld \
    && chown -R mysql:mysql /run/mysqld \
    && mysql_install_db --user=mysql --datadir=/var/lib/mysql --skip-test-db

# Copy WordPress files from source to web directory
RUN cp -r /usr/src/wordpress/* /var/www/html/ \
    && mkdir -p /var/www/html/wp-content/plugins \
    && mkdir -p /var/www/html/wp-content/themes \
    && mkdir -p /var/www/html/wp-content/uploads

# Download and install SportsPress plugin and dev tools
WORKDIR /tmp
RUN wget --max-redirect=0 https://downloads.wordpress.org/plugin/sportspress.2.7.31.zip -O sportspress.zip \
    && unzip sportspress.zip -d /var/www/html/wp-content/plugins/ \
    && rm sportspress.zip \
    && wget --max-redirect=0 https://downloads.wordpress.org/plugin/user-switching.1.12.1.zip -O user-switching.zip \
    && unzip user-switching.zip -d /var/www/html/wp-content/plugins/ \
    && rm user-switching.zip \
    && wget --max-redirect=0 https://downloads.wordpress.org/plugin/query-monitor.4.0.7.zip -O query-monitor.zip \
    && unzip query-monitor.zip -d /var/www/html/wp-content/plugins/ \
    && rm query-monitor.zip \
    && wget --max-redirect=0 https://downloads.wordpress.org/plugin/debug-bar.1.1.8.zip -O debug-bar.zip \
    && unzip debug-bar.zip -d /var/www/html/wp-content/plugins/ \
    && rm debug-bar.zip \
    && wget --max-redirect=0 https://downloads.wordpress.org/plugin/woocommerce.11.0.1.zip -O woocommerce.zip \
    && unzip woocommerce.zip -d /var/www/html/wp-content/plugins/ \
    && rm woocommerce.zip \
    && curl --proto "=https" -fsSL https://github.com/Automattic/wordpress-mcp/archive/295b5cc.zip -o wordpress-mcp.zip \
    && unzip wordpress-mcp.zip -d /var/www/html/wp-content/plugins/ \
    && mv /var/www/html/wp-content/plugins/wordpress-mcp-* /var/www/html/wp-content/plugins/wordpress-mcp \
    && rm wordpress-mcp.zip \
    && curl --proto "=https" -fsSL https://github.com/WordPress/abilities-api/archive/5f64910.zip -o abilities-api.zip \
    && unzip abilities-api.zip -d /var/www/html/wp-content/plugins/ \
    && mv /var/www/html/wp-content/plugins/abilities-api-* /var/www/html/wp-content/plugins/abilities-api \
    && rm abilities-api.zip
WORKDIR /var/www/html

# Copy configuration files from organized directories
COPY config/wordpress/wp-config.php /var/www/html/
COPY config/wordpress/mu-plugins/ /var/www/html/wp-content/mu-plugins/
COPY config/supervisor/supervisord.conf /etc/supervisord.conf
COPY config/supervisor/conf.d /etc/supervisor/conf.d
COPY config/mariadb/init-db.sql /docker-entrypoint-initdb.d/
COPY config/mariadb/my.cnf /etc/my.cnf.d/99-test-optimizations.cnf
COPY config/nginx/nginx.conf /etc/nginx/nginx.conf
COPY config/php/php-fpm.conf /usr/local/etc/php-fpm.d/www.conf
COPY config/php/xdebug.ini /usr/local/etc/php/conf.d/docker-php-ext-xdebug.ini
COPY config/php/mailpit.ini /usr/local/etc/php/conf.d/mailpit.ini

# Create tmpfs mount point for temporary files
RUN mkdir -p /dev/shm && chmod 1777 /dev/shm

# Copy setup script
COPY config/scripts/setup-test-data.sh /usr/local/bin/
COPY config/scripts/start.sh /usr/local/bin/
COPY config/scripts/generate-extra-data.php /usr/local/bin/
COPY config/scripts/fixtures-registration.sh /usr/local/bin/
COPY config/scripts/fixtures-waitlist.sh /usr/local/bin/
COPY config/scripts/fixtures-freescout-bridge.sh /usr/local/bin/
COPY config/scripts/mu-plugins/spb-mail-capture.php /usr/local/bin/
RUN chmod +x /usr/local/bin/setup-test-data.sh /usr/local/bin/start.sh \
    /usr/local/bin/fixtures-registration.sh /usr/local/bin/fixtures-waitlist.sh \
    /usr/local/bin/fixtures-freescout-bridge.sh

# Create necessary directories and set proper permissions
RUN mkdir -p /var/log/nginx /var/lib/nginx/tmp \
    && touch /var/log/php_errors.log \
    && chown -R www-data:www-data /var/www/html \
    && chmod -R 755 /var/www/html \
    && chown -R mysql:mysql /var/lib/mysql \
    && chown -R www-data:www-data /var/log/nginx \
    && chown -R www-data:www-data /var/lib/nginx \
    && chown www-data:www-data /var/log/php_errors.log

# Set default sport for SportsPress demo data
ENV SPORTSPRESS_SPORT=ice-hockey

EXPOSE 80

# Use supervisord to manage nginx, php-fpm, and MariaDB
CMD ["/usr/local/bin/start.sh"]

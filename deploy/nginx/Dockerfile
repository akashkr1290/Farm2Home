FROM nginx:1.27-alpine
RUN apk add --no-cache openssl
COPY nginx.conf /etc/nginx/nginx.conf
COPY conf.d/ /etc/nginx/templates/
COPY 40-edids-certs.sh /docker-entrypoint.d/40-edids-certs.sh
RUN chmod +x /docker-entrypoint.d/40-edids-certs.sh && rm -f /etc/nginx/conf.d/default.conf

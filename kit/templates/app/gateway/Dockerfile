FROM alpine:3.24.4
RUN apk add --no-cache squid socat
COPY squid.conf allowed-domains.txt /etc/squid/
RUN sed -i 's/\r$//' /etc/squid/squid.conf /etc/squid/allowed-domains.txt
USER squid
RUN squid -k parse -f /etc/squid/squid.conf
CMD ["sh", "-c", "socat TCP-LISTEN:$UI_PORT,fork,reuseaddr TCP:dev:$UI_PORT & socat TCP-LISTEN:$API_PORT,fork,reuseaddr TCP:dev:$API_PORT & exec squid -N -f /etc/squid/squid.conf"]

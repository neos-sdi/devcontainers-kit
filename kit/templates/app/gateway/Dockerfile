FROM alpine:3.24.4
RUN apk add --no-cache squid socat
COPY squid.conf allowed-domains.txt /etc/squid/
RUN sed -i 's/\r$//' /etc/squid/squid.conf /etc/squid/allowed-domains.txt
USER squid
RUN squid -k parse -f /etc/squid/squid.conf
# Ports fixes de la boite : 4200 (Angular) et 5075 (API), quels que soient les ports Windows.
CMD ["sh", "-c", "socat TCP-LISTEN:4200,fork,reuseaddr TCP:dev:4200 & socat TCP-LISTEN:5075,fork,reuseaddr TCP:dev:5075 & exec squid -N -f /etc/squid/squid.conf"]

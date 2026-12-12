#!/bin/sh
# bypass router setup (idempotent)
[ -s /tmp/adhosts ] || cp -f /var/config/adhosts /tmp/adhosts 2>/dev/null
ip addr add 192.168.1.250/24 dev br0 2>/dev/null
killall udhcpd dhcpd radvd 2>/dev/null
if ! grep -q BYPASS_DNS /var/dnsmasq.conf 2>/dev/null; then
echo "# BYPASS_DNS" > /var/dnsmasq.conf
echo "no-resolv" >> /var/dnsmasq.conf
echo "cache-size=10000" >> /var/dnsmasq.conf
echo "addn-hosts=/tmp/adhosts" >> /var/dnsmasq.conf
echo "server=119.29.29.29" >> /var/dnsmasq.conf
echo "server=223.5.5.5" >> /var/dnsmasq.conf
echo "all-servers" >> /var/dnsmasq.conf
echo "server=/lan/192.168.1.1" >> /var/dnsmasq.conf
echo "log-queries" >> /var/dnsmasq.conf
echo "log-facility=/var/tmp/dnsq.log" >> /var/dnsmasq.conf
touch /var/config/adhosts
killall dnsmasq 2>/dev/null
fi
iptables -C OUTPUT -p udp --sport 67 -j DROP 2>/dev/null || iptables -I OUTPUT 1 -p udp --sport 67 -j DROP
ip6tables -C OUTPUT -p udp --sport 547 -j DROP 2>/dev/null || ip6tables -I OUTPUT 1 -p udp --sport 547 -j DROP
ip6tables -C OUTPUT -p icmpv6 --icmpv6-type 134 -j DROP 2>/dev/null || ip6tables -I OUTPUT 1 -p icmpv6 --icmpv6-type 134 -j DROP
iptables -t nat -C POSTROUTING -s 192.168.1.0/24 -o br0 -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -s 192.168.1.0/24 -o br0 -j MASQUERADE
iptables -C FORWARD -i br0 -o br0 -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i br0 -o br0 -j ACCEPT
for p in 80 443 23; do
iptables -t nat -C PREROUTING -d 192.168.1.250 -p tcp --dport $p -j DNAT --to-destination 192.168.1.1:$p 2>/dev/null || iptables -t nat -A PREROUTING -d 192.168.1.250 -p tcp --dport $p -j DNAT --to-destination 192.168.1.1:$p
iptables -t nat -C POSTROUTING -d 192.168.1.1 -p tcp --dport $p -j SNAT --to-source 192.168.1.250 2>/dev/null || iptables -t nat -A POSTROUTING -d 192.168.1.1 -p tcp --dport $p -j SNAT --to-source 192.168.1.250
done
iptables -C INPUT -s 192.168.1.0/24 -p udp --dport 53 -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -s 192.168.1.0/24 -p udp --dport 53 -j ACCEPT
iptables -C INPUT -s 192.168.1.0/24 -p tcp --dport 53 -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -s 192.168.1.0/24 -p tcp --dport 53 -j ACCEPT
# SMB whitelist: only IPs listed in /var/config/allow_ips
touch /var/config/allow_ips 2>/dev/null
iptables -C INPUT -p tcp --dport 445 -j DROP 2>/dev/null || iptables -I INPUT 1 -p tcp --dport 445 -j DROP
for ip in $(cat /var/config/allow_ips 2>/dev/null); do
  case "$ip" in \#*|"") continue;; esac
  iptables -C INPUT -s "$ip" -p tcp --dport 445 -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -s "$ip" -p tcp --dport 445 -j ACCEPT
done
# FTP whitelist: enable by creating /var/config/ftp_restrict
if [ -f /var/config/ftp_restrict ]; then
  for port in 21 2121; do
    iptables -C INPUT -p tcp --dport $port -j DROP 2>/dev/null || iptables -I INPUT 1 -p tcp --dport $port -j DROP
  done
  for ip in $(cat /var/config/allow_ips 2>/dev/null); do
    case "$ip" in \#*|"") continue;; esac
    for port in 21 2121; do
      iptables -C INPUT -s "$ip" -p tcp --dport $port -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -s "$ip" -p tcp --dport $port -j ACCEPT
    done
  done
fi
ip route replace default via 192.168.1.1 dev br0 2>/dev/null
ip route replace 192.168.1.0/24 dev br0 src 192.168.1.250 table 260 2>/dev/null

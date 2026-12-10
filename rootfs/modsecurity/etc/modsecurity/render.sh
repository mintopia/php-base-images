# shellcheck shell=sh
# Sourced by docker-entrypoint.sh. Renders the env-driven WAF config; Off renders nothing.
case "${MODSECURITY_RULE_ENGINE:=Off}" in
	Off) ;;
	DetectionOnly | On)
		MODSECURITY_RENDER_DIR=/tmp/modsecurity
		mkdir -p "$MODSECURITY_RENDER_DIR"
		echo "SecRuleEngine $MODSECURITY_RULE_ENGINE" > "$MODSECURITY_RENDER_DIR/env.conf"
		cat > "$MODSECURITY_RENDER_DIR/main.conf" <<MAIN
Include /etc/modsecurity/modsecurity.conf
Include /etc/modsecurity/crs-setup.conf
Include $MODSECURITY_RENDER_DIR/env.conf
Include /etc/modsecurity/crs/rules/*.conf
MAIN
		if [ -d /etc/frankenphp ]; then
			CADDY_WAF="coraza_waf {
directives \`Include $MODSECURITY_RENDER_DIR/main.conf\`
}"
			export CADDY_WAF
		fi
		;;
	*) echo "MODSECURITY_RULE_ENGINE must be Off, DetectionOnly or On, got '$MODSECURITY_RULE_ENGINE'" >&2; exit 1 ;;
esac

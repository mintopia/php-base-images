# shellcheck shell=sh
# Sourced by docker-entrypoint.sh. Renders the env-driven WAF config; Off renders nothing.

# $1 variable, $2 its value, $3 maximum, $4 description. No leading zeros: shells read them as octal.
modsecurity_number() {
	case "$2" in
		'' | *[!0-9]* | 0* | ??????????*) ;;
		*) if [ "$2" -le "$3" ]; then return 0; fi ;;
	esac
	echo "$1 must be $4, got '$2'" >&2
	exit 1
}

modsecurity_number MODSECURITY_PARANOIA_LEVEL "${MODSECURITY_PARANOIA_LEVEL:=1}" 4 "a whole number from 1 to 4"
modsecurity_number MODSECURITY_INBOUND_ANOMALY_THRESHOLD "${MODSECURITY_INBOUND_ANOMALY_THRESHOLD:=5}" 999999999 "a positive whole number"
modsecurity_number MODSECURITY_OUTBOUND_ANOMALY_THRESHOLD "${MODSECURITY_OUTBOUND_ANOMALY_THRESHOLD:=4}" 999999999 "a positive whole number"
case "${MODSECURITY_AUDIT_LOG:=Off}" in
	Off | On) ;;
	*) echo "MODSECURITY_AUDIT_LOG must be Off or On, got '$MODSECURITY_AUDIT_LOG'" >&2; exit 1 ;;
esac

# $1 before|after. Same convention as the owasp/modsecurity-crs images: *-after-crs.conf loads after the CRS, other files before it.
modsecurity_user_rules() {
	for f in /etc/modsecurity.d/*.conf; do
		[ -f "$f" ] || continue
		case "$(printf %s "${f##*/}" | tr "[:upper:]" "[:lower:]")" in
			*-after-crs.conf) [ "$1" = after ] || continue ;;
			*) [ "$1" = before ] || continue ;;
		esac
		echo "Include $f"
	done
}

case "${MODSECURITY_RULE_ENGINE:=Off}" in
	Off) ;;
	DetectionOnly | On)
		MODSECURITY_RENDER_DIR=/tmp/modsecurity
		mkdir -p "$MODSECURITY_RENDER_DIR"
		{
			echo "SecRuleEngine $MODSECURITY_RULE_ENGINE"
			echo "SecAction \"id:900000,phase:1,pass,t:none,nolog,setvar:tx.blocking_paranoia_level=$MODSECURITY_PARANOIA_LEVEL\""
			echo "SecAction \"id:900110,phase:1,pass,t:none,nolog,setvar:tx.inbound_anomaly_score_threshold=$MODSECURITY_INBOUND_ANOMALY_THRESHOLD,setvar:tx.outbound_anomaly_score_threshold=$MODSECURITY_OUTBOUND_ANOMALY_THRESHOLD\""
			if [ "$MODSECURITY_AUDIT_LOG" = On ]; then
				echo "SecAuditEngine RelevantOnly"
				echo "SecAuditLogType Serial"
				echo "SecAuditLogFormat JSON"
				echo "SecAuditLog /dev/stdout"
				echo "SecAuditLogParts ABIJDEFHZ"
			fi
		} > "$MODSECURITY_RENDER_DIR/env.conf"
		{
			echo "Include /etc/modsecurity/modsecurity.conf"
			echo "Include /etc/modsecurity/crs-setup.conf"
			echo "Include $MODSECURITY_RENDER_DIR/env.conf"
			modsecurity_user_rules before
			echo "Include /etc/modsecurity/crs/rules/*.conf"
			modsecurity_user_rules after
		} > "$MODSECURITY_RENDER_DIR/main.conf"
		if [ -d /etc/frankenphp ]; then
			CADDY_WAF="coraza_waf {
directives \`Include $MODSECURITY_RENDER_DIR/main.conf\`
}"
			export CADDY_WAF
		fi
		;;
	*) echo "MODSECURITY_RULE_ENGINE must be Off, DetectionOnly or On, got '$MODSECURITY_RULE_ENGINE'" >&2; exit 1 ;;
esac

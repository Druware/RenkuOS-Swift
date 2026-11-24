#!/bin/sh
# Run on the VM by run.sh: with-server.sh <port> <command...> serves www/ with python3's
# http.server on 127.0.0.1:<port> while the command runs, then stops the server, so that no
# server outlives the test even when it fails. Exits with the command's status.
set -u
port=$1
shift
(cd www && exec python3 -u -m http.server --bind 127.0.0.1 "$port") < /dev/null > http.log 2>&1 &
server=$!
i=0
until grep -q Serving http.log; do
	i=$((i + 1))
	if [ "$i" -ge 50 ] || ! kill -0 "$server" 2> /dev/null; then
		echo "http.server did not start" >&2
		cat http.log >&2
		kill "$server" 2> /dev/null
		exit 1
	fi
	sleep 0.2
done
"$@"
status=$?
kill "$server"
wait "$server"
exit "$status"

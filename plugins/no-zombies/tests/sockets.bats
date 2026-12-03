#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helpers

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/config"
  export NZ_SESSION="sock-session-$$"
  export NZ_NETSTAT_FILE="$BATS_TEST_TMPDIR/table"
  export NZ_LSOF_FILE="$BATS_TEST_TMPDIR/lsof"
  unset NZ_SOCKET_LIMIT
}

# Recorded BSD netstat -an output: 2 TIME_WAIT, 3 ESTABLISHED.
bsd_table() {
  cat > "$NZ_NETSTAT_FILE" <<'EOF'
Active Internet connections (including servers)
Proto Recv-Q Send-Q  Local Address          Foreign Address        (state)
tcp4       0      0  127.0.0.1.5000         127.0.0.1.50001        ESTABLISHED
tcp4       0      0  127.0.0.1.5000         127.0.0.1.50002        ESTABLISHED
tcp4       0      0  127.0.0.1.5000         127.0.0.1.50003        ESTABLISHED
tcp4       0      0  127.0.0.1.5000         127.0.0.1.50004        TIME_WAIT
tcp4       0      0  127.0.0.1.5000         127.0.0.1.50005        TIME_WAIT
tcp4       0      0  *.5000                 *.*                    LISTEN
EOF
}

# Recorded ss -tan output: 1 TIME-WAIT, 2 ESTAB.
ss_table() {
  cat > "$NZ_NETSTAT_FILE" <<'EOF'
State      Recv-Q Send-Q Local Address:Port  Peer Address:Port
ESTAB      0      0      10.0.0.1:22         10.0.0.2:5555
ESTAB      0      0      10.0.0.1:22         10.0.0.2:5556
TIME-WAIT  0      0      10.0.0.1:80         10.0.0.3:6000
LISTEN     0      128    0.0.0.0:22          0.0.0.0:*
EOF
}

lsof_table() {
  cat > "$NZ_LSOF_FILE" <<'EOF'
COMMAND   PID USER   FD   TYPE NODE NAME
node      101 me     10u  IPv4 TCP  127.0.0.1:5000->127.0.0.1:50001 (ESTABLISHED)
node      101 me     11u  IPv4 TCP  127.0.0.1:5000->127.0.0.1:50002 (ESTABLISHED)
node      101 me     12u  IPv4 TCP  127.0.0.1:5000->127.0.0.1:50003 (ESTABLISHED)
curl      202 me     5u   IPv4 TCP  127.0.0.1:50004->127.0.0.1:5000 (TIME_WAIT)
EOF
}

@test "report counts BSD netstat output and lists top processes" {
  bsd_table
  lsof_table
  run "$NZ" report
  [ "$status" -eq 0 ]
  [[ "$output" == *"Sockets: 2 TIME_WAIT, 3 ESTABLISHED"* ]]
  [[ "$output" == *"Sockets top: 3 node (pid 101)"* ]]
  [[ "$output" == *"Sockets top: 1 curl (pid 202)"* ]]
}

@test "report counts ss output" {
  ss_table
  run "$NZ" report
  [[ "$output" == *"Sockets: 1 TIME_WAIT, 2 ESTABLISHED"* ]]
}

@test "quiet stays silent under the limit" {
  bsd_table
  run "$NZ" report --quiet
  [ -z "$output" ]
}

@test "quiet speaks up past the limit from NZ_SOCKET_LIMIT" {
  bsd_table
  NZ_SOCKET_LIMIT=4 run "$NZ" report --quiet
  [ "${#lines[@]}" -eq 1 ]
  [[ "$output" == *"sockets high (2 TIME_WAIT, 3 ESTABLISHED)"* ]]
}

@test "the limit can come from the user config" {
  bsd_table
  mkdir -p "$XDG_CONFIG_HOME/no-zombies"
  # The table holds 5; the report speaks up only past the limit. Bash 3.2
  # does not fail a test on a mid-test [[ ]], so the || return 1 is needed.
  printf 'socket-limit 4\n' > "$XDG_CONFIG_HOME/no-zombies/config"
  run "$NZ" report --quiet
  [[ "$output" == *"sockets high"* ]] || return 1
  printf 'socket-limit 5\n' > "$XDG_CONFIG_HOME/no-zombies/config"
  run "$NZ" report --quiet
  [ -z "$output" ]
}

@test "socket counts never block nz run" {
  bsd_table
  NZ_SOCKET_LIMIT=1 run "$NZ" run -- true
  [ "$status" -eq 0 ]
}

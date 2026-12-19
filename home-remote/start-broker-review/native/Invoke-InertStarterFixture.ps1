# Requires no account configuration and touches no network/agent/task.
if($args.Count -ne 0 -or $env:CAFE_STARTER_AGENT_DIGEST -cne ('1'*64) -or
   $env:CAFE_STARTER_VERSION -cne '2000.01.01.1' -or -not $env:CAFE_STARTER_PARENT){exit 65}
exit 23

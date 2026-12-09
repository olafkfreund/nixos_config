# plan-status and plan-report run this store copy of the checker, so code on a task branch never runs in a viewer.
{ pkgs }:
{
  status = pkgs.writeShellScriptBin "plan-status" ''
    exec ${pkgs.python3}/bin/python3 -I ${../../scripts/check_plan_evidence.py} --status-json "$@"
  '';
  report = pkgs.writeShellScriptBin "plan-report" ''
    exec ${pkgs.python3}/bin/python3 -I ${../../scripts/check_plan_evidence.py} --report "$@"
  '';
}

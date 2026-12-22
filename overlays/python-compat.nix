_final: prev:
let
  mcp1Python3Packages = prev.python3Packages.overrideScope (
    pyFinal: _pyPrev: {
      mcp = pyFinal.buildPythonPackage rec {
        pname = "mcp";
        version = "1.30.0";
        format = "wheel";
        src = prev.fetchPypi {
          inherit pname version format;
          dist = "py3";
          python = "py3";
          hash = "sha256-Zm7bUAlQPhBHydYDRqdW+UsmHwXMJiXyPUHHKP/EhNA=";
        };
        dependencies =
          with pyFinal;
          [
            anyio
            httpx
            httpx-sse
            jsonschema
            pydantic
            pydantic-settings
            pyjwt
            python-multipart
            sse-starlette
            starlette
            typing-extensions
            typing-inspection
            uvicorn
          ]
          ++ pyjwt.optional-dependencies.crypto;
        pythonImportsCheck = [ "mcp" ];
      };
    }
  );
in
{
  # arr-suite-mcp uses the low-level Server.list_tools() decorators that mcp 2
  # removed. Build it against the mcp 1.x wheel until it supports mcp 2.
  customPkgs = prev.customPkgs // {
    arr-suite-mcp = prev.customPkgs.arr-suite-mcp.override {
      python3Packages = mcp1Python3Packages;
    };
  };
}

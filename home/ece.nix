# ECE coursework stack: circuit simulation, HDL/FPGA, lab instruments, and
# one combined scientific Python 3.13 environment
# (cocotb upstream does not support Python 3.14+ yet). This also
# carries the quant-finance packages (pandas, polars, scikit-learn, ipython)
# that used to live in dev.nix's own pythonForQuant -- only one full
# python3.withPackages closure can live in home.packages at once without
# colliding on shared paths (bin/pydoc3, share/gdb/*), so it was merged here.
#
# verilator, yosys, gtkwave stay out of this list — already in dev.nix.
#
# `mathematica` is deliberately absent: it is a paid, requireFile package (it
# cannot build until you add the licensed installer to the store) and it is
# not in the Texas A&M software store. sympy in the python env below covers
# the CAS work. To add it later, put `mathematica` back and run
#   nix hash file <installer>            # confirm which nixpkgs entry matches
#   nix-store --add-fixed sha256 <installer>
# nixpkgs 15.0.0 expects Wolfram_15.sh
# (sha256-5GulP3FM7p/RBKJskVzywPGJMS90GNATpczcceKmUKo=), or Wolfram_15_LIN.sh
# with `mathematica.override { webdoc = true; }`. `wolfram-engine` (free for
# developers, no notebook GUI) needs the same manual store add.
{ pkgs, ... }:

{
  home.packages = with pkgs; [
    # --------- Circuit Simulation ---------
    ngspice
    qucs-s

    # --------- HDL / FPGA ---------
    nextpnr
    sby
    surfer
    openfpgaloader

    # --------- Lab Instruments ---------
    pulseview

    # --------- PCB Design ---------
    kicad

    # --------- Scientific Python (single combined env) ---------
    (python313.withPackages (
      ps: with ps; [
        # Mathematics / scientific computing
        numpy
        scipy
        sympy
        matplotlib
        control

        # Quant finance (moved from dev.nix's pythonForQuant)
        pandas
        polars
        scikit-learn
        ipython

        # Two upstream/nixpkgs bugs on this snapshot, neither ours to fix:
        # 1. skrf's test suite fails because numpy now raises ComplexWarning
        #    as an error where skrf's eigendecomposition code
        #    (mathFunctions.py) discards an imaginary part into a real
        #    array -- skip the check phase.
        # 2. nixpkgs' derivation is missing typing-extensions, which skrf's
        #    own METADATA declares as a runtime dependency, tripping
        #    pythonRuntimeDepsCheckHook -- add it back.
        (scikit-rf.overridePythonAttrs (old: {
          doCheck = false;
          dependencies = old.dependencies ++ [ typing-extensions ];
        }))

        # HDL verification
        cocotb

        # Instrumentation / serial communication (pyvisa-py is the open
        # backend; pyusb supplies its USB transport)
        pyvisa
        pyvisa-py
        pyserial
        pyusb
      ]
    ))
  ];
}

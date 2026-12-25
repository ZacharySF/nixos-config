# Starts this host's boot loader in a VM whose firmware has no keys, which is
# the state the laptop is in after its platform key is cleared in the BIOS.
{ inputs }:
{
  name = "secure-boot";
  node.specialArgs = { inherit inputs; };

  nodes.machine = { lib, pkgs, ... }: {
    imports = [ ./secure-boot.nix ];

    virtualisation = {
      useBootLoader = true;
      useEFIBoot = true;
    };
    boot.loader.timeout = 0;

    # The disk image is built before the keys exist, and the VM's firmware
    # ships no certificates of its own.
    boot.lanzaboote.allowUnsigned = true;
    boot.lanzaboote.autoEnrollKeys.includeFirmwareBuiltinKeys = lib.mkForce false;

    environment.systemPackages = [ pkgs.sbctl pkgs.sbsigntool ];
  };

  testScript = ''
    machine.start(allow_reboot=True)
    machine.wait_for_unit("multi-user.target")

    machine.succeed("sbctl create-keys")
    machine.succeed("/run/current-system/bin/switch-to-configuration boot >&2")

    with subtest("Every program the firmware starts is signed"):
        machine.succeed(
            "find /boot/EFI/BOOT /boot/EFI/systemd /boot/EFI/Linux -iname '*.efi' -print0"
            " | xargs -0 -n1 sbverify --cert /var/lib/sbctl/keys/db/db.pem >&2"
        )

    machine.succeed("systemctl restart prepare-sb-auto-enroll.service")
    machine.reboot()

    with subtest("NixOS starts with Secure Boot on"):
        machine.wait_for_unit("multi-user.target")
        status = machine.succeed("bootctl status")
        assert "Secure Boot: enabled" in status, status
  '';
}

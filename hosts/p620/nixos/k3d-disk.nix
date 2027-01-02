# The k3d cluster's data on its own disk (#4056). On /mnt/build, ending a container
# waits for everything another build still has to write.
# The names are those of the Docker volumes of the two nodes: if the cluster is made
# again, `docker inspect k3d-factory-server-0` shows the new ones.
{ lib, ... }:
let
  volumes = {
    server-k3s = "c5f03a39e78c461d8e5decd904d01eefbdf838bc37add11e841e4a3271241381";
    server-kubelet = "2d02aae4a8913fbafe928b8fc66961e2308d630f3c45587209976de4f25aee6b";
    agent-k3s = "1da6a7f69722dfd73a9eab9e6658eb660e9f2b1436e2eb2d71be9da685ba7017";
    agent-kubelet = "7c20337ccd35e711e6890e9d2a5e789697806a96dd86512ca25bef7f1ae838da";
  };
  target = id: "/mnt/build/docker/volumes/${id}/_data";
  targets = map target (lib.attrValues volumes);
in
{
  fileSystems = lib.mapAttrs'
    (name: id: lib.nameValuePair (target id) {
      device = "/mnt/img_pool/k3s/${name}";
      fsType = "none";
      options = [
        "bind"
        "nofail"
        "x-systemd.requires-mounts-for=/mnt/img_pool"
        "x-systemd.requires-mounts-for=/mnt/build"
      ];
    })
    volumes;

  # Without the mounts the cluster would start on the old data below them.
  systemd.services.docker.unitConfig.RequiresMountsFor = targets;
  systemd.services.containerd.unitConfig.RequiresMountsFor = targets;
}

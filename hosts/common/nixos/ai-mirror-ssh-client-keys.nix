# Public halves of the p620 ai-mirror client identities, one per target host
# (#3364). The private keys stay in ~/.ssh/ai-mirror/ on p620, outside Nix.
{
  p620 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGibqMjnTnal7eHCClLlRsWek1umha+tDDs26PSLfoeS ai-mirror-p620";
  razer = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH878lpT48ml+p3TSj0wj9NQv4jgfyE2VAT5353aBbAV ai-mirror-razer";
  p510 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPBwY4MMW+LlKGyYaoDAzPHGnzefh5NQEgD82zJ6LY/p ai-mirror-p510";
}

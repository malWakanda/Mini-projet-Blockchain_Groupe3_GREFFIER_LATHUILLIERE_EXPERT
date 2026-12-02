const assert = require("node:assert/strict");
const { ethers, artifacts } = require("hardhat");

const Choix = { Aucun: 0, Pour: 1, Contre: 2, Abstention: 3 };
const Statut = { EnCours: 0n, Cloturee: 1n, Approuvee: 2n, Rejetee: 3n };

describe("AG de copropriete", () => {
  let owner, s1, s2, s3, s4, a, b, c, intrus;
  let registre, vote, token;

  /** Attend un revert avec l'erreur personnalisee donnee. */
  async function refuse(promesse, nom) {
    try {
      await (await promesse).wait();
    } catch (e) {
      const data = e.data ?? e.error?.data;
      const ifaces = [registre.interface, vote.interface, token.interface];
      const trouve = ifaces.map((i) => { try { return i.parseError(data)?.name; } catch { return null; } }).find(Boolean);
      assert.ok(trouve === nom || String(e.message).includes(nom), `attendu ${nom}, recu ${trouve ?? e.message}`);
      return;
    }
    assert.fail(`la transaction aurait du echouer (${nom})`);
  }
  const ok = async (p) => (await p).wait();

  beforeEach(async () => {
    [owner, s1, s2, s3, s4, a, b, c, intrus] = await ethers.getSigners();
    registre = await ethers.deployContract("CoproRegistry", ["AA0000000", "1 rue de l'Exemple, Paris", "AG-2026-01"]);
    vote = await ethers.deployContract("CoproVoting", [registre.target]);
    token = await ethers.getContractAt("CoproToken", await registre.token());
    await ok(registre.setModuleVote(vote.target));
    await ok(registre.ajouterSyndic(s1.address));
    await ok(registre.connect(s1).ajouterCoproprietaire(a.address, 100)); // 10000
    await ok(registre.connect(s1).ajouterCoproprietaire(b.address, 60)); //  3600
    await ok(registre.connect(s1).ajouterCoproprietaire(c.address, 50)); //  2500
  });

  it("emet surface au carre, sans decimale", async () => {
    assert.equal(await token.decimals(), 0n);
    assert.equal(await token.balanceOf(a.address), 10000n);
    assert.equal(await token.totalSupply(), 16100n);
  });

  it("limite a 3 syndics et reserve leur nomination a l'owner", async () => {
    await ok(registre.ajouterSyndic(s2.address));
    await ok(registre.ajouterSyndic(s3.address));
    await refuse(registre.ajouterSyndic(s4.address), "TropDeSyndics");
    await ok(registre.retirerSyndic(s3.address));
    await ok(registre.ajouterSyndic(s4.address));
    await refuse(registre.connect(s1).ajouterSyndic(intrus.address), "OwnableUnauthorizedAccount");
    const role = await registre.SYNDIC_ROLE();
    await refuse(registre.grantRole(role, intrus.address), "AccessControlUnauthorizedAccount");
    await refuse(registre.connect(a).renounceRole(await registre.COPROPRIETAIRE_ROLE(), a.address), "OperationDesactivee");
  });

  it("reserve la whitelist aux syndics", async () => {
    await refuse(registre.ajouterCoproprietaire(intrus.address, 10), "AccessControlUnauthorizedAccount");
    await refuse(registre.connect(s1).ajouterCoproprietaire(a.address, 10), "DejaInscrit");
    await refuse(registre.connect(s1).ajouterCoproprietaire(intrus.address, 0), "SurfaceInvalide");
    await refuse(registre.connect(s1).ajouterCoproprietaire(vote.target, 10), "AdresseInvalide");
  });

  it("ajuste et detruit les jetons avec la whitelist", async () => {
    await ok(registre.connect(s1).modifierSurface(a.address, 110));
    assert.equal(await token.balanceOf(a.address), 12100n);
    await ok(registre.connect(s1).modifierSurface(a.address, 10));
    assert.equal(await token.balanceOf(a.address), 100n);
    await ok(registre.connect(s1).retirerCoproprietaire(a.address));
    assert.equal(await token.balanceOf(a.address), 0n);
    assert.equal(await registre.nombreCoproprietaires(), 2n);
  });

  it("interdit tout transfert libre, y compris via approve", async () => {
    await refuse(token.connect(a).transfer(b.address, 1), "TransfertInterdit");
    await refuse(token.connect(a).transfer(intrus.address, 1), "TransfertInterdit");
    await refuse(token.connect(a).transfer(vote.target, 1), "TransfertInterdit");
    await ok(token.connect(a).approve(b.address, 5));
    await refuse(token.connect(b).transferFrom(a.address, b.address, 5), "TransfertInterdit");
    await refuse(token.connect(a).verrouiller(b.address, 1), "AppelantNonAutorise");
    await refuse(token.connect(owner).emettre(intrus.address, 1), "AppelantNonAutorise");
  });

  it("approuve a l'article 25 et restitue les jetons", async () => {
    await ok(vote.connect(s1).ouvrirResolution("Ravalement"));
    await ok(vote.connect(a).voter(1, Choix.Pour));
    await ok(vote.connect(b).voter(1, Choix.Contre));
    assert.equal(await token.balanceOf(a.address), 0n);
    assert.equal(await token.balanceOf(vote.target), 13600n);
    await ok(vote.connect(s1).cloturerResolution(1));
    const r = await vote.consulterResolution(1);
    assert.equal(r.statut, Statut.Approuvee); // 10000 * 2 > 16100
    assert.equal(r.referenceAG, "AG-2026-01");
    assert.equal(await token.balanceOf(a.address), 10000n);
    assert.equal(await token.balanceOf(b.address), 3600n);
    assert.equal(await token.balanceOf(vote.target), 0n);
    assert.equal((await vote.bulletins(1, a.address)).poids, 10000n);
  });

  it("rejette si Pour ne depasse pas 50 % de toutes les voix, meme sans opposant", async () => {
    await ok(vote.connect(s1).ouvrirResolution("Ascenseur"));
    await ok(vote.connect(b).voter(1, Choix.Pour));
    await ok(vote.connect(c).voter(1, Choix.Pour)); // 6100 sur 16100
    await ok(vote.connect(s1).cloturerResolution(1));
    assert.equal((await vote.consulterResolution(1)).statut, Statut.Rejetee);
  });

  it("rejette une egalite exacte a 50 %", async () => {
    await ok(registre.connect(s1).retirerCoproprietaire(c.address));
    await ok(registre.connect(s1).modifierSurface(b.address, 100));
    await ok(vote.connect(s1).ouvrirResolution("Egalite"));
    await ok(vote.connect(a).voter(1, Choix.Pour));
    await ok(vote.connect(s1).cloturerResolution(1));
    assert.equal((await vote.consulterResolution(1)).statut, Statut.Rejetee);
  });

  it("bloque les votes invalides et les changements pendant un vote", async () => {
    await refuse(vote.connect(a).ouvrirResolution("X"), "NonAutorise");
    await ok(vote.connect(s1).ouvrirResolution("X"));
    await refuse(vote.connect(s1).ouvrirResolution("Y"), "ResolutionDejaActive");
    await refuse(vote.connect(intrus).voter(1, Choix.Pour), "NonAutorise");
    await refuse(vote.connect(a).voter(1, Choix.Aucun), "ChoixInvalide");
    await refuse(vote.connect(a).voter(2, Choix.Pour), "StatutIncorrect");
    await ok(vote.connect(a).voter(1, Choix.Abstention));
    await refuse(vote.connect(a).voter(1, Choix.Pour), "DejaVote");
    await refuse(registre.connect(s1).ajouterCoproprietaire(intrus.address, 20), "VoteOuvert");
    await refuse(registre.connect(s1).retirerCoproprietaire(a.address), "VoteOuvert");
    await refuse(registre.setModuleVote(vote.target), "VoteOuvert");
    await refuse(vote.restituerJetons(1, 10), "StatutIncorrect");
    await refuse(vote.connect(a).cloturerResolution(1), "NonAutorise");
    await ok(vote.connect(s1).cloturerResolution(1));
    await refuse(vote.connect(b).voter(1, Choix.Pour), "StatutIncorrect");
    await refuse(vote.connect(s1).cloturerResolution(1), "StatutIncorrect");
  });

  it("reutilise les jetons pour la resolution suivante", async () => {
    for (const id of [1, 2]) {
      await ok(vote.connect(s1).ouvrirResolution("R" + id));
      await ok(vote.connect(a).voter(id, Choix.Pour));
      await ok(vote.connect(s1).cloturerResolution(id));
    }
    assert.equal(await token.balanceOf(a.address), 10000n);
  });

  it("la pause bloque le vote", async () => {
    await ok(vote.connect(s1).ouvrirResolution("Pause"));
    await ok(registre.pause());
    await refuse(vote.connect(a).voter(1, Choix.Pour), "SystemeEnPause");
    await refuse(vote.connect(s1).cloturerResolution(1), "SystemeEnPause");
    await ok(registre.unpause());
    await ok(vote.connect(a).voter(1, Choix.Pour));
  });

  it("transfere la propriete en deux etapes", async () => {
    await ok(registre.transferOwnership(s4.address));
    assert.equal(await registre.owner(), owner.address);
    await ok(registre.connect(s4).acceptOwnership());
    assert.equal(await registre.owner(), s4.address);
    await refuse(registre.pause(), "OwnableUnauthorizedAccount");
    await refuse(registre.connect(s4).renounceOwnership(), "OperationDesactivee");
  });

  it("remplace le module de vote et desactive l'ancien", async () => {
    const v2 = await ethers.deployContract("CoproVoting", [registre.target]);
    await refuse(registre.setModuleVote(intrus.address), "ModuleInvalide");
    await ok(registre.setModuleVote(v2.target));
    await refuse(vote.connect(s1).ouvrirResolution("Ancien"), "ModuleInactif");
    await ok(v2.connect(s1).ouvrirResolution("Nouveau"));
    await ok(v2.connect(a).voter(1, Choix.Pour));
    await ok(v2.connect(s1).cloturerResolution(1));
    assert.equal(await token.balanceOf(a.address), 10000n);
  });

  it("restitue par lots au-dela de 50 votants, meme en pause", async () => {
    const wallets = [];
    for (let i = 0; i < 60; i++) {
      const w = ethers.Wallet.createRandom().connect(ethers.provider);
      await ok(owner.sendTransaction({ to: w.address, value: ethers.parseEther("1") }));
      await ok(registre.connect(s1).ajouterCoproprietaire(w.address, 10));
      wallets.push(w);
    }
    await ok(vote.connect(s1).ouvrirResolution("Grande copro"));
    for (const w of wallets) await ok(vote.connect(w).voter(1, Choix.Pour));
    const recu = await ok(vote.connect(s1).cloturerResolution(1));
    console.log("      gas cloture + 50 restitutions :", recu.gasUsed.toString());
    assert.equal((await vote.consulterResolution(1)).statut, Statut.Cloturee);
    await refuse(vote.connect(s1).ouvrirResolution("Trop tot"), "ResolutionDejaActive");
    await ok(registre.pause());
    await ok(vote.connect(intrus).restituerJetons(1, 1000));
    assert.equal((await vote.consulterResolution(1)).statut, Statut.Rejetee);
    assert.equal(await token.balanceOf(vote.target), 0n);
    for (const w of wallets) assert.equal(await token.balanceOf(w.address), 100n);
    await refuse(vote.restituerJetons(1, 10), "StatutIncorrect");
  });

  it("affiche les couts en gas et la taille des contrats", async () => {
    const g = async (p) => (await ok(p)).gasUsed.toString();
    console.log("      ajouterCoproprietaire :", await g(registre.connect(s1).ajouterCoproprietaire(intrus.address, 40)));
    console.log("      ouvrirResolution      :", await g(vote.connect(s1).ouvrirResolution("Gas")));
    console.log("      voter (1er)           :", await g(vote.connect(a).voter(1, Choix.Pour)));
    console.log("      voter (suivant)       :", await g(vote.connect(b).voter(1, Choix.Pour)));
    console.log("      cloture (2 votants)   :", await g(vote.connect(s1).cloturerResolution(1)));
    for (const n of ["CoproRegistry", "CoproVoting", "CoproToken"]) {
      const art = await artifacts.readArtifact(n);
      const taille = (art.deployedBytecode.length - 2) / 2;
      console.log(`      ${n} : ${taille} octets`);
      assert.ok(taille < 24576);
    }
    for (const [n, args] of [["CoproRegistry", ["AA0000000", "x", "y"]], ["CoproVoting", [registre.target]]]) {
      const f = await ethers.getContractFactory(n);
      const tx = await f.getDeployTransaction(...args);
      console.log(`      deploiement ${n} :`, (await ethers.provider.estimateGas(tx)).toString());
    }
    console.log("      setModuleVote         :", await g(registre.setModuleVote(vote.target)));
  });
});

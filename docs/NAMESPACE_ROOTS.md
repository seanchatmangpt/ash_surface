# NAMESPACE_ROOTS

Standing: PARTIAL

Inventory of ontology namespace roots used by ash_surface and its neighbours, with the
operator decisions required before any public target is chosen. No target IRI is invented here.

## Observed bindings

| prefix | IRI | file |
|---|---|---|
| surf: | https://github.com/seanchatmangpt/ash_surface# | ontology.ttl line 2 |
| surf: | https://chatmangpt.com/ontologies/surface# | ontology/surface_wai_aria.ttl line 1 |
| surf: | https://chatmangpt.com/ontologies/surface# | priv/ggen/surface-opcodes/ontology.ttl line 1 |
| surf: | https://ash-surface.dev/ontology/castle-intake# | conformance/castle-capability-intake.ttl line 2 |
| vsm: | https://chatmangpt.com/ontologies/vsm# | ontology/surface_wai_aria.ttl line 4; priv/ggen/surface-opcodes/ontology.ttl line 4 |
| sa2a: | urn:sa2a:vocab# | ash_dspy lib/ash_dspy/sa2a/agent_card.ex line 153 |

## Findings

- The prefix `surf:` is bound to three different IRIs across four files. Terms minted
  under one IRI are different RDF terms under another: any cross-file query or SHACL shape
  that assumes one `surf:` silently matches nothing.
- `vsm:` is a private chatmangpt.com root, not a public ontology.
- `urn:sa2a:vocab#` is a URN namespace with no dereferenceable document.

## Operator decisions needed

1. DECISION-NS-1: which single IRI is canonical for `surf:` (the github.com repo IRI, the
   chatmangpt.com surface IRI, or a new persistent public identifier such as a w3id.org
   registration). Pending; the castle-intake IRI likely stays distinct as a separate module
   vocabulary, confirm.
2. DECISION-NS-2: whether `vsm:` maps onto an existing public ontology or is published
   under an owned persistent identifier.
3. DECISION-NS-3: public target for `urn:sa2a:vocab#` (ash_a2a/ash_dspy shared vocabulary),
   including whether ash_a2a already publishes a w3id.org root to adopt.
4. DECISION-NS-4: migration policy: rebind in place with a skos/owl equivalence note, or
   keep old IRIs as owl:sameAs aliases for one release.

Until decided, no file is rebound. Registered as BLOCKED on operator input.

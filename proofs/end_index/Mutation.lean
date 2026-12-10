module
prelude
public import Spec
public import Captured
import Anneal.MirWp.V2StepShield

namespace Mutation
open Trusted.MirAst Trusted.MirSemantics Anneal.MirWp

private noncomputable abbrev entry := entryProgForBody Captured.program 0
private abbrev mem : CallerMemory := ⟨[]⟩
private abbrev q := Spec.query 1 1 2 mem
private abbrev failure := TerminalOut.returned ⟨.adtVal 1 (.tuple [.tuple []]), mem⟩

-- Evaluate the mutant's captured program independently of the original proof.
private theorem actual : BehaviorV2 entry q failure := by
  have h := initStateV2_ok_of_admitted (p := entry) (body := Captured.body_0)
    (q := q) rfl rfl ⟨rfl, rfl, rfl, rfl, rfl⟩
  apply (wellFormed_and_behaviorV2_of_runsV2 h ?_).2
  repeat' apply runsV2_step rfl
  exact runsV2_done rfl rfl

public theorem exact_fit_refutes_contract : ¬ Spec.contract Captured.program := by
  intro claimed
  have impossible := (claimed 1 1 2 mem rfl).1.2 failure actual
  change failure = .returned ⟨.adtVal 0 (.tuple [Spec.usizeValue 2]), mem⟩ at impossible
  cases impossible

end Mutation

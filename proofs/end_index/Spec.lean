module
prelude
public import Trusted.MirSemantics

@[expose] public section

namespace Spec

open Trusted.MirAst Trusted.MirSemantics

def usizeValue (n : BitVec 64) : Val :=
  .scalar ⟨.isize, false, BitVec.ofNat 128 n.toNat⟩

-- A mathematical sum fits the buffer exactly when it is a valid end index.
-- Since the buffer length is a usize, this also excludes integer overflow.
def result (start length bufferLength : BitVec 64) : Val :=
  let endOffset := start.toNat + length.toNat
  if endOffset ≤ bufferLength.toNat then
    .adtVal 0 (.tuple [.scalar ⟨.isize, false, BitVec.ofNat 128 endOffset⟩])
  else
    .adtVal 1 (.tuple [.tuple []])

def query (start length bufferLength : BitVec 64) (memory : CallerMemory) : Query :=
  ⟨[usizeValue start, usizeValue length, usizeValue bufferLength], memory⟩

noncomputable def contract (program : Program) : Prop :=
  ∀ (start length bufferLength : BitVec 64) (memory : CallerMemory),
    validCallerMemory memory = true →
    let entry := entryProgForBody program 0
    let input := query start length bufferLength memory
    let output : TerminalOut := .returned ⟨result start length bufferLength, memory⟩
    SatisfiesPostV2 entry input (fun outcome => outcome = output) ∧
      (¬ DivergesV2 entry input) ∧ BehaviorV2 entry input output

noncomputable def specs : SpecsV2 := ⟨fun _ _ => True, contract⟩

end Spec

end

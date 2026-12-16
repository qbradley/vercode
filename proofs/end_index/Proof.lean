module
prelude
public import Expected
import Anneal.MirWp.V2StepShield
import Anneal.InitLemmas

namespace Proof

open Trusted.MirAst Trusted.MirSemantics Anneal.MirWp
open Anneal.InitLemmas

private abbrev usize := MirTy.int .isize false
private abbrev modulus := intWidthModulus .isize
private noncomputable abbrev scalar (n : Nat) : ScalarVal :=
  ⟨.isize, false, truncateBits .isize (BitVec.ofNat 128 n)⟩
private noncomputable abbrev word (n : Nat) := Val.scalar (scalar n)
private abbrev err := Val.adtVal 1 (.tuple [.tuple []])
private noncomputable abbrev ok (n : Nat) := Val.adtVal 0 (.tuple [word n])
private noncomputable abbrev entry := entryProgForBody Captured.program 0
private noncomputable abbrev input (a n b : Nat) (m : CallerMemory) : Query :=
  ⟨[word a, word n, word b], m⟩

private theorem wordValid (n : Nat) : checkValV2 (word n) usize = true :=
  checkVal_scalar_truncateBits .isize false _

private theorem decodeWord {n : Nat} (h : n < modulus) :
    decodeScalar (scalar n) = Int.ofNat n := by
  change Int.ofNat (truncateBits .isize (truncateBits .isize (BitVec.ofNat 128 n))).toNat = _
  rw [truncateBits_idem, truncateBits_ofNat_of_lt .isize h,
    bv_toNat_ofNat_of_lt (Nat.lt_of_lt_of_le h (intWidthModulus_le_pow_128 .isize))]

private theorem validInputs (a n b : Nat) (m : CallerMemory)
    (hm : validCallerMemory m = true) :
    ValidEntryArgsV2 Captured.body_0 (input a n b m) := by
  refine ⟨hm, ?_, rfl, rfl, rfl⟩
  · change checkArgsMatchV2 [word a, word n, word b] [usize, usize, usize] = true
    simp only [checkArgsMatchV2, wordValid]
    rfl

private theorem checkedAdd (m : MemoryState) {a n : Nat}
    (ha : a < modulus) (hn : n < modulus) :
    execCoreCallWithMemOutcome m (.numCheckedAdd .isize false)
      [(usize, word a), (usize, word n)] (.option usize) =
      .ok (.optionVal (if a + n < modulus then some (word (a+n)) else none)) m := by
  let z := decodeScalar (scalar a) + decodeScalar (scalar n)
  let raw := bvOfInt 128 z
  let low := truncateBits .isize raw
  change CoreCallOutcome.ofExcept
    (if intHostOverflow false z || (low != raw) then .ok (.optionVal none, m)
     else .ok (.optionVal (some (.scalar ⟨.isize, false, low⟩)), m)) = _
  have flag : (intHostOverflow false z || (low != raw)) =
      decide (z < 0 ∨ z ≥ Int.ofNat modulus) := unsigned_overflow_flag_eq .isize z
  rw [flag]
  have hz : z = Int.ofNat (a+n) := by
    unfold z
    rw [decodeWord ha, decodeWord hn]
    rfl
  rw [hz]
  have nonneg : ¬ Int.ofNat (a+n) < 0 :=
    fun h => Nat.not_lt_zero _ ((int_ofNat_lt_iff _ 0).mp h)
  cases Decidable.em (a + n < modulus) with
  | inl hs =>
    have noOverflow : ¬ (Int.ofNat (a+n) < 0 ∨ Int.ofNat (a+n) ≥ Int.ofNat modulus) :=
      fun h => h.elim nonneg (fun ge => (Nat.not_le_of_gt hs) ((int_ofNat_le_iff _ _).mp ge))
    have rawEq : raw = BitVec.ofNat 128 (a+n) := by
      unfold raw
      rw [hz]
      apply bitVec_eq_of_toNat_eq
      exact bvOfInt_ofNat_toNat 128 (a+n)
    rw [decide_eq_false noOverflow, ite_eq_left hs]
    dsimp only [low]
    rw [rawEq]
    rfl
  | inr hs =>
    have overflow : Int.ofNat (a+n) ≥ Int.ofNat modulus :=
      (int_ofNat_le_iff _ _).mpr (Nat.le_of_not_gt hs)
    rw [decide_eq_true (Or.inr overflow : Int.ofNat (a+n) < 0 ∨ _), ite_eq_right hs]
    rfl

private noncomputable abbrev init (a n b : Nat) (m : CallerMemory) : State :=
  stateV2 (frameV2 0 0 0 (initLocalsLoop Captured.body_0 [word a, word n, word b]
    0 Captured.body_0.locals)) m (entryMemoryWithCaller m)

private abbrev u := LocalSlot.immediate none
private abbrev d := LocalSlot.dead
private abbrev v (x : Val) := LocalSlot.immediate (some x)
private noncomputable abbrev st (bb i : Nat) (m : CallerMemory) (ls : List LocalSlot) :=
  stateV2 (frameV2 0 bb i ls) m (entryMemoryWithCaller m)
private noncomputable abbrev afterAdd (a n b : Nat) (m : CallerMemory)
    (o : Option Val) := st 1 0 m
  [u, v (word a), v (word n), v (word b), u, u, u, v (.optionVal o),
   u, u, d, u, d, u, d, d, d, d, d, d, u, d, d]

-- Check the MIR once up to the checked-add result; downstream paths can then
-- reason about `Some` and `None` independently.
private theorem toOption (a n b : Nat) (m : CallerMemory)
    (o : Option Val) (valid : checkValV2 (.optionVal o) (.option usize) = true)
    (call : execCoreCallWithMemOutcome (entryMemoryWithCaller m) (.numCheckedAdd .isize false)
      [(usize, word a), (usize, word n)] (.option usize) = .ok (.optionVal o) (entryMemoryWithCaller m)) :
    RunsToV2 entry (init a n b m) (afterAdd a n b m o) := by
  repeat' apply RunsToV2.step rfl
  apply RunsToV2.step
  · apply evalStepV2_assign_local (body := Captured.body_0) rfl rfl rfl rfl rfl
    exact writePlaceDestV2_immediate_ok (wordValid a) rfl rfl
  repeat' apply RunsToV2.step rfl
  apply RunsToV2.step
  · apply evalStepV2_assign_local (body := Captured.body_0) rfl rfl rfl rfl rfl
    exact writePlaceDestV2_immediate_ok (wordValid n) rfl rfl
  change RunsToV2 _ (st 0 8 m
    [u, v (word a), v (word n), v (word b), u, u, u, u, v (word a), v (word n),
     d, u, d, u, d, d, d, d, d, d, u, d, d]) _
  apply RunsToV2.step
  · apply evalStepV2_coreCall_contract_ok (body := Captured.body_0)
      rfl rfl rfl rfl rfl rfl rfl rfl call
    exact writePlaceV2_immediate_ok valid rfl rfl
  exact .refl _

private theorem returnNone (a n b : Nat) (m : CallerMemory)
    (hm : validCallerMemory m = true) :
    RunsV2 entry (fun o => o = .returned ⟨err, m⟩) (afterAdd a n b m none) := by
  repeat' apply runsV2_step rfl
  apply runsV2_done
  · exact evalStepV2_return_entry_ok hm rfl rfl rfl rfl rfl rfl rfl rfl rfl rfl rfl
  · rfl

private theorem okOrSome (m : MemoryState) (k : Nat) :
    execCoreCallWithMemOutcome m .optionOkOr
      [(.option usize, .optionVal (some (word k))), (Captured.ty_0, .tuple [])]
      Captured.ty_6 = .ok (ok k) m := by
  change CoreCallOutcome.ofExcept (if checkValV2 (word k) usize then
    Except.ok (ok k, m) else Except.error FaultKind.undefined) = _
  rw [wordValid]
  rfl

private theorem okChecks (k : Nat) : checkValV2 (ok k) Captured.ty_6 = true := by
  change (checkValV2 (word k) usize && true) = true
  rw [wordValid]
  rfl

private theorem continueChecks (k : Nat) : checkValV2 (ok k) Captured.ty_9 = true := by
  change (checkValV2 (word k) usize && true) = true
  rw [wordValid]
  rfl

private noncomputable abbrev compareBlock (a n b k : Nat) (m : CallerMemory) := st 5 0 m
  [u, v (word a), v (word n), v (word b), u, v (ok k), d, d, d, d, d,
   u, d, u, d, d, d, d, d, d, u, d, d]

private theorem toCompare (a n b k : Nat) (m : CallerMemory) :
    RunsToV2 entry (afterAdd a n b m (some (word k))) (compareBlock a n b k m) := by
  repeat' apply RunsToV2.step rfl
  apply RunsToV2.step
  · apply evalStepV2_coreCall_contract_ok (body := Captured.body_0)
      rfl rfl rfl rfl rfl rfl rfl rfl (okOrSome _ k)
    exact writePlaceV2_immediate_ok (okChecks k) rfl rfl
  repeat' apply RunsToV2.step rfl
  apply RunsToV2.step
  · apply evalStepV2_coreCall_contract_ok (body := Captured.body_0)
      rfl rfl rfl rfl rfl rfl rfl rfl rfl
    exact writePlaceV2_immediate_ok (continueChecks k) rfl rfl
  exact .step rfl (.step rfl (.step rfl (.step rfl (.refl _))))

private theorem compareWords {k b : Nat} (hk : k < modulus) (hb : b < modulus) :
    evalBinOp .gt (word k) (word b) = .ok (.bool (decide (b < k))) := by
  change Except.ok (Val.bool (decide (decodeScalar (scalar k) > decodeScalar (scalar b)))) = _
  rw [decodeWord hk, decodeWord hb]
  simp only [GT.gt, int_ofNat_lt_iff]

private noncomputable abbrev branch (a n b k : Nat) (m : CallerMemory) (gt : Bool) :=
  st 5 12 m [u, v (word a), v (word n), v (word b), v (word k), d, d, d,
    d, d, d, u, d, u, d, d, v .unit, v (.bool gt), u, u, u, d, d]

private theorem readGt {ls ls1 ls2 : List LocalSlot} {mem : MemoryState}
    {x y : Operand} {k b : Nat} (hk : k < modulus) (hb : b < modulus)
    (hx : evalPrimitiveOperandV2 Captured.body_0.locals ls mem x = .ok (word k, ls1, mem))
    (hy : evalPrimitiveOperandV2 Captured.body_0.locals ls1 mem y = .ok (word b, ls2, mem)) :
    evalRvalueV2 Captured.body_0.locals ls mem .bool (.binaryOp .gt x y) =
      .ok (.bool (decide (b < k)), ls2, mem) := by
  unfold evalRvalueV2
  dsimp only
  rw [hx]
  dsimp only
  rw [hy]
  dsimp only
  rw [compareWords hk hb]

private theorem toBranch (a n b k : Nat) (m : CallerMemory)
    (hk : k < modulus) (hb : b < modulus) :
    RunsToV2 entry (compareBlock a n b k m) (branch a n b k m (decide (b < k))) := by
  apply RunsToV2.step rfl
  apply RunsToV2.step
  · apply evalStepV2_assign_local (body := Captured.body_0) rfl rfl rfl rfl rfl
    exact writePlaceDestV2_immediate_ok (wordValid k) rfl rfl
  apply RunsToV2.step
  · apply evalStepV2_assign_local (body := Captured.body_0) rfl rfl rfl rfl rfl
    exact writePlaceDestV2_immediate_ok (wordValid k) rfl rfl
  repeat' apply RunsToV2.step rfl
  apply RunsToV2.step
  · apply evalStepV2_assign_local (body := Captured.body_0) rfl rfl rfl rfl rfl
    exact writePlaceDestV2_immediate_ok (wordValid k) rfl rfl
  apply RunsToV2.step rfl
  apply RunsToV2.step
  · apply evalStepV2_assign_local (body := Captured.body_0) rfl rfl rfl rfl rfl
    exact writePlaceDestV2_immediate_ok (wordValid b) rfl rfl
  change RunsToV2 _ (st 5 11 m [u, v (word a), v (word n), v (word b),
    v (word k), d, d, d, d, d, d, u, d, u, d, d, v .unit, u,
    v (word k), v (word b), u, d, d]) _
  apply RunsToV2.step
  · apply evalStepV2_assign_local (body := Captured.body_0) rfl rfl rfl rfl
      (readGt hk hb rfl rfl) rfl
  exact .refl _

private theorem returnPast (a n b k : Nat) (m : CallerMemory) (hm : validCallerMemory m = true) :
    RunsV2 entry (fun o => o = .returned ⟨err, m⟩) (branch a n b k m true) := by
  repeat' apply runsV2_step rfl
  apply runsV2_done
  · exact evalStepV2_return_entry_ok hm rfl rfl rfl rfl rfl rfl rfl rfl rfl rfl rfl
  · rfl

private noncomputable abbrev packLocals (a n b k : Nat) (last : LocalSlot) :=
  [u, v (word a), v (word n), v (word b), v (word k), d, d, d, d, d, d,
   u, d, u, d, d, d, d, d, d, u, d, last]

private theorem packOk (a n b k : Nat) (mem : MemoryState) :
    evalRvalueV2 Captured.body_0.locals (packLocals a n b k (v (word k))) mem
      Captured.ty_6 (.aggregateAdtEnum Captured.ty_6 0 [.move ⟨22, []⟩]) =
      .ok (ok k, packLocals a n b k u, mem) := by
  change (if !(checkValV2 (word k) usize && true) then Except.error FaultKind.unsupported
    else Except.ok (ok k, packLocals a n b k u, mem)) = _
  rw [wordValid]
  rfl

private theorem returnInside (a n b k : Nat) (m : CallerMemory) (hm : validCallerMemory m = true) :
    RunsV2 entry (fun o => o = .returned ⟨ok k, m⟩) (branch a n b k m false) := by
  repeat' apply runsV2_step rfl
  apply runsV2_step
  · apply evalStepV2_assign_local (body := Captured.body_0) rfl rfl rfl rfl rfl
    exact writePlaceDestV2_immediate_ok (wordValid k) rfl rfl
  change RunsV2 _ _ (st 9 7 m (packLocals a n b k (v (word k))))
  apply runsV2_step
  · apply evalStepV2_assign_local (body := Captured.body_0) rfl rfl rfl rfl (packOk a n b k _)
    exact writePlaceDestV2_immediate_ok (okChecks k) rfl rfl
  repeat' apply runsV2_step rfl
  apply runsV2_done
  · apply evalStepV2_return_entry_ok hm rfl rfl rfl rfl rfl rfl rfl rfl rfl
    · rfl
    · rfl
  · rfl

private noncomputable abbrev result (a n b : Nat) :=
  if a+n ≤ b then ok (a+n) else err

-- An overflowing mathematical sum is larger than every representable buffer.
-- Otherwise the comparison block distinguishes an exact fit from a past-end.
private theorem run (a n b : Nat) (m : CallerMemory)
    (ha : a < modulus) (hn : n < modulus) (hb : b < modulus)
    (hm : validCallerMemory m = true) :
    RunsV2 entry (fun o => o = .returned ⟨result a n b, m⟩) (init a n b m) := by
  have add := checkedAdd (entryMemoryWithCaller m) ha hn
  cases Decidable.em (a+n < modulus) with
  | inl fits =>
    rw [ite_eq_left fits] at add
    apply runsToV2_runsV2 (toOption a n b m (some (word (a+n)))
      (wordValid (a+n)) add)
    apply runsToV2_runsV2 (toCompare a n b (a+n) m)
    apply runsToV2_runsV2 (toBranch a n b (a+n) m fits hb)
    unfold result
    cases Decidable.em (a+n ≤ b) with
    | inl inside =>
      rw [ite_eq_left inside, decide_eq_false (Nat.not_lt_of_ge inside)]
      exact returnInside a n b (a+n) m hm
    | inr past =>
      rw [ite_eq_right past, decide_eq_true (Nat.lt_of_not_ge past)]
      exact returnPast a n b (a+n) m hm
  | inr overflow =>
    rw [ite_eq_right overflow] at add
    apply runsToV2_runsV2 (toOption a n b m none rfl add)
    unfold result
    rw [ite_eq_right (fun fit => overflow (Nat.lt_of_le_of_lt fit hb))]
    exact returnNone a n b m hm

private theorem execution (a n b : Nat) (m : CallerMemory)
    (ha : a < modulus) (hn : n < modulus) (hb : b < modulus)
    (hm : validCallerMemory m = true) :
    ∃ fuel, execProgV2 entry fuel (input a n b m)
      (fun o => o = .returned ⟨result a n b, m⟩) := by
  apply execProgV2_of_runsV2 (s₀ := init a n b m)
  · exact initStateV2_ok_of_admitted (body := Captured.body_0) rfl rfl (validInputs a n b m hm)
  · exact run a n b m ha hn hb hm

private theorem specWord (a : BitVec 64) : word a.toNat = Spec.usizeValue a := by
  unfold word scalar Spec.usizeValue
  rw [truncateBits_ofNat_of_lt .isize a.isLt]

private theorem contract : Spec.contract Captured.program := by
  intro a n b m hm
  let ⟨_, h⟩ := execution a.toNat n.toNat b.toNat m a.isLt n.isLt b.isLt hm
  have hInput : input a.toNat n.toNat b.toNat m = Spec.query a n b m := by
    unfold input Spec.query
    rw [specWord, specWord, specWord]
  have hResult : result a.toNat n.toNat b.toNat = Spec.result a n b := by
    unfold result Spec.result
    cases Decidable.em (a.toNat + n.toNat ≤ b.toNat) with
    | inr past => rw [ite_eq_right past, ite_eq_right past]
    | inl inside =>
      rw [ite_eq_left inside, ite_eq_left inside]
      unfold ok word scalar
      rw [truncateBits_ofNat_of_lt .isize (Nat.lt_of_le_of_lt inside b.isLt)]
  rw [hInput, hResult] at h
  let ⟨_, behavior, noDivergence, post⟩ := spec_and_behaviorV2_of_exec_eq h
  exact ⟨post _ rfl, noDivergence, behavior⟩

private theorem canonical {x : Val} (h : checkValV2 x usize = true) :
    ∃ n : Nat, n < modulus ∧ x = word n := by
  let ⟨bits, same, trunc⟩ := checkValV2_int_iff.mp h
  have bound := nat_mod_lt bits.toNat (intWidth_modulus_pos .isize)
  rw [← toNat_truncateBits, trunc] at bound
  refine ⟨bits.toNat, bound, same.trans ?_⟩
  unfold word scalar
  have eq : BitVec.ofNat 128 bits.toNat = bits := by
    apply bitVec_eq_of_toNat_eq
    exact bv_toNat_ofNat_of_lt bits.isLt
  rw [eq, trunc]

private theorem safety (q : Query) (valid : ValidEntryArgsV2 Captured.body_0 q) :
    WellFormedV2 entry q := by
  have hArgs : checkArgsMatchV2 q.args [usize, usize, usize] = true := valid.2.1
  let ⟨x, rest, hx, validX, validRest⟩ := checkArgsMatchV2_cons_iff.mp hArgs
  let ⟨y, z, hyz, validY, validZ⟩ := checkArgsMatchV2_pair_inv validRest
  let ⟨a, ha, xa⟩ := canonical validX
  let ⟨n, hn, yn⟩ := canonical validY
  let ⟨b, hb, zb⟩ := canonical validZ
  have same : q = input a n b q.callerMem := by
    cases q
    dsimp only at hx ⊢
    rw [hx, hyz, xa, yn, zb]
  let ⟨_, h⟩ := execution a n b q.callerMem ha hn hb valid.1
  rw [same]
  exact (spec_and_behaviorV2_of_exec_eq h).1

public theorem verify : Expected.claim := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, ?_, contract⟩
  intro id body found
  cases id with
  | zero =>
    cases found
    exact ⟨rfl, rfl, fun q valid _ => safety q valid⟩
  | succ id => cases id <;> cases found

end Proof

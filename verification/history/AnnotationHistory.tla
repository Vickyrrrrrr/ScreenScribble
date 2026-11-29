---- MODULE AnnotationHistory ----
EXTENDS Naturals, Sequences

CONSTANT Mode
VARIABLES canvas, pending, saved, phase

Original == <<1, 2, 3>>
vars == <<canvas, pending, saved, phase>>
Init == /\ canvas = Original
        /\ pending = <<>>
        /\ saved = <<>>
        /\ phase = "idle"

Remove(seq, i) == SubSeq(seq, 1, i - 1) \o SubSeq(seq, i + 1, Len(seq))
Insert(seq, entry) ==
    LET i == IF entry[2] <= Len(seq) + 1 THEN entry[2] ELSE Len(seq) + 1 IN SubSeq(seq, 1, i - 1) \o <<entry[1]>> \o SubSeq(seq, i, Len(seq))

RECURSIVE Restore(_, _), RestoreForward(_, _)
Restore(seq, log) ==
    IF Len(log) = 0 THEN seq ELSE Restore(Insert(seq, log[Len(log)]), SubSeq(log, 1, Len(log) - 1))
RestoreForward(seq, log) ==
    IF Len(log) = 0 THEN seq ELSE RestoreForward(Insert(seq, Head(log)), Tail(log))

Begin == /\ phase = "idle"
         /\ phase' = "erasing"
         /\ UNCHANGED <<canvas, pending, saved>>

Erase == /\ phase = "erasing"
         /\ \E i \in 1..Len(canvas):
               /\ pending' = Append(pending, <<canvas[i], i>>)
               /\ canvas' = Remove(canvas, i)
         /\ UNCHANGED <<saved, phase>>

Commit == /\ phase = "erasing"
          /\ saved' = pending
          /\ pending' = <<>>
          /\ phase' = IF Len(pending) > 0 THEN "erased" ELSE "idle"
          /\ UNCHANGED canvas

Finish == Commit
Interrupt ==
    IF Mode = "dropPending"
    THEN /\ phase = "erasing"
         /\ phase' = "idle"
         /\ pending' = <<>>
         /\ UNCHANGED <<canvas, saved>>
    ELSE Commit

Undo == /\ phase = "erased"
        /\ canvas' = IF Mode = "restoreForward" THEN RestoreForward(canvas, saved) ELSE Restore(canvas, saved)
        /\ phase' = "restored"
        /\ UNCHANGED <<pending, saved>>

RECURSIVE Replay(_, _)
Replay(seq, log) ==
    IF Len(log) = 0 THEN seq ELSE Replay(Remove(seq, Head(log)[2]), Tail(log))

Redo == /\ phase = "restored"
        /\ canvas' = Replay(canvas, saved)
        /\ phase' = "erased"
        /\ UNCHANGED <<pending, saved>>

Next == Begin \/ Erase \/ Finish \/ Interrupt \/ Undo \/ Redo

OrderPreserved == \A i, j \in 1..Len(canvas): i < j => canvas[i] < canvas[j]
UndoRestoresCanvas == phase = "restored" => canvas = Original
InterruptClearsPending == phase # "erasing" => Len(pending) = 0
EraseIsUndoable == phase = "idle" => canvas = Original
====

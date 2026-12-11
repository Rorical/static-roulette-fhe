class_name DuelSide
extends RefCounted
## What one participant of a duel has in front of them.

var sanity := Duel.MAX_SANITY
var items: Array[Item.Type] = []
## A jammed side cannot use items until its turn has passed.
var is_jammed := false

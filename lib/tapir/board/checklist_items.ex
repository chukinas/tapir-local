defmodule Tapir.Board.ChecklistItems do
  @moduledoc """
  Checklist items in a note: lines written `- [ ] text` or `- [x] text`.

  In a checklist task's permanent note each item has an id, which a bid's
  ticks go by. It is worked out from the item's text, until a reworded item
  keeps the id it had: those are recorded with the task as `{text, id}` pairs,
  called `recorded` here.
  """

  @doc "Every item of a note, in order, with its line number, counted from 0."
  def items(note, recorded \\ []) do
    parsed =
      for {line, number} <- note |> String.split("\n") |> Enum.with_index(),
          {mark, text} <- List.wrap(item(line)),
          do: %{line: number, text: text, ticked: mark != " "}

    texts = MapSet.new(parsed, & &1.text)
    recorded = for {text, id} <- recorded, text in texts, into: %{}, do: {text, id}
    reserved = recorded |> Map.values() |> MapSet.new()

    {items, _used} =
      Enum.map_reduce(parsed, MapSet.new(), fn item, used ->
        id = recorded[item.text]

        id =
          if id && id not in used, do: id, else: new_id(item.text, MapSet.union(used, reserved))

        {Map.put(item, :id, id), MapSet.put(used, id)}
      end)

    items
  end

  @doc "The ids to record for a note: those its texts alone don't give."
  def to_record(items) do
    items
    |> Enum.uniq_by(& &1.text)
    |> Enum.reject(&(&1.id == id(&1.text, 0)))
    |> Enum.map(&{&1.text, &1.id})
  end

  @doc """
  What to record once a note is edited. An item keeps its id wherever it
  moves to, and when it is reworded in place (see `same_spot?/2` and
  `likeness/2`). Any other is a new item.
  """
  def carry(old_note, recorded, new_note) do
    old = items(old_note, recorded)
    new = items(new_note)

    {kept, {old_left, new_left}} = pair_same_texts(old, new)
    kept = pair_reworded(kept, spots(old, kept, :old), spots(new, kept, :new), old_left, new_left)
    ids = Map.new(kept, fn {old, new} -> {new.line, old.id} end)

    {items, _used} =
      Enum.map_reduce(new, MapSet.new(Map.values(ids)), fn item, used ->
        id = ids[item.line] || new_id(item.text, used)
        {%{item | id: id}, MapSet.put(used, id)}
      end)

    to_record(items)
  end

  defp pair_same_texts(old, new) do
    {kept, old_left} =
      Enum.reduce(new, {[], old}, fn item, {kept, left} ->
        case Enum.find(left, &(&1.text == item.text)) do
          nil -> {kept, left}
          match -> {[{match, item} | kept], List.delete(left, match)}
        end
      end)

    matched = MapSet.new(kept, fn {_, item} -> item.line end)
    {kept, {old_left, Enum.reject(new, &(&1.line in matched))}}
  end

  defp pair_reworded(kept, old_spots, new_spots, old_left, new_left) do
    pairs =
      for old <- old_left,
          new <- new_left,
          same_spot?(old_spots[old.line], new_spots[new.line]),
          likeness = likeness(old.text, new.text),
          do: {likeness, old, new}

    pairs
    |> Enum.sort_by(&elem(&1, 0), :desc)
    |> Enum.reduce({kept, []}, fn {_, old, new}, {kept, taken} ->
      if {:old, old.line} in taken or {:new, new.line} in taken,
        do: {kept, taken},
        else: {[{old, new} | kept], [{:old, old.line}, {:new, new.line} | taken]}
    end)
    |> elem(0)
  end

  # For each item, the kept ones nearest before and after it.
  defp spots(items, kept, side) do
    ids =
      Map.new(kept, fn {old, new} -> {if(side == :old, do: old.line, else: new.line), old.id} end)

    before = nearest(items, ids)
    later = items |> Enum.reverse() |> nearest(ids)
    Map.new(items, &{&1.line, {before[&1.line], later[&1.line]}})
  end

  defp nearest(items, ids) do
    {pairs, _} =
      Enum.map_reduce(items, nil, fn item, last -> {{item.line, last}, ids[item.line] || last} end)

    Map.new(pairs)
  end

  defp same_spot?({before, later}, {new_before, new_later}),
    do: before == new_before or later == new_later

  # How alike two texts are, up to 1, or nil when they are different items:
  # alike means one holds every word of the other, or most letters agree.
  defp likeness(old, new) do
    {old_words, new_words} = {words(old), words(new)}

    same =
      for {:eq, part} <- String.myers_difference(String.downcase(old), String.downcase(new)),
          reduce: 0,
          do: (count -> count + String.length(part))

    letters = 2 * same / max(String.length(old) + String.length(new), 1)

    holds? =
      MapSet.size(old_words) > 0 and MapSet.size(new_words) > 0 and
        (MapSet.subset?(old_words, new_words) or MapSet.subset?(new_words, old_words))

    if holds? or letters >= 0.75, do: letters
  end

  defp words(text),
    do: ~r/[\p{L}\p{N}]+/u |> Regex.scan(String.downcase(text)) |> MapSet.new(&hd/1)

  defp new_id(text, used) do
    Stream.iterate(0, &(&1 + 1)) |> Stream.map(&id(text, &1)) |> Enum.find(&(&1 not in used))
  end

  # `turn` tells apart items that would share an id.
  defp id(text, turn) do
    seed = if turn == 0, do: text, else: "#{text}\n#{turn}"
    :sha256 |> :crypto.hash(seed) |> Base.encode32(case: :lower) |> binary_part(0, 6)
  end

  @doc "The note with every item unticked."
  def untick_all(note), do: Regex.replace(~r/^( *- \[)[xX]\]/m, note, "\\1 ]")

  @doc "Ticks the items with these ids."
  def tick(note, recorded, ids) do
    for %{ticked: false} = item <- items(note, recorded), item.id in ids, reduce: note do
      note -> toggle(note, item.line)
    end
  end

  @doc "Ticks or unticks the item on a line, counted from 0. Any other line stays."
  def toggle(note, line) do
    note
    |> String.split("\n")
    |> List.update_at(line, fn text ->
      case Regex.run(~r/^(\s*- \[)([ xX])(\].*)\z/su, text, capture: :all_but_first) do
        [start, " ", rest] -> start <> "x" <> rest
        [start, _ticked, rest] -> start <> " " <> rest
        nil -> text
      end
    end)
    |> Enum.join("\n")
  end

  @doc "An item line's indent, mark and text, or nil for any other line."
  def parse(line) do
    case Regex.run(~r/^( *)- \[([ xX])\] ?([^\r\n]*)\z/u, line, capture: :all_but_first) do
      [indent, mark, text] -> {indent, mark, text}
      nil -> nil
    end
  end

  defp item(line) do
    with {_indent, mark, text} <- parse(line), do: {mark, String.trim(text)}
  end
end

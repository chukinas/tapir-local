defmodule Tapir.Board.ChecklistItems do
  @moduledoc """
  Checklist items in a note: lines written `- [ ] text` or `- [x] text`.
  """

  @doc "The text of every ticked item."
  def ticked(note) do
    for line <- String.split(note, "\n"), {mark, text} <- List.wrap(item(line)), mark != " " do
      text
    end
  end

  @doc "The note with every item unticked."
  def untick_all(note), do: Regex.replace(~r/^( *- \[)[xX]\]/m, note, "\\1 ]")

  @doc "Ticks the first unticked item matching each text."
  def tick(note, texts) do
    texts
    |> Enum.filter(&is_binary/1)
    |> Enum.reduce(String.split(note, "\n"), fn text, lines ->
      wanted = {" ", String.trim(text)}

      case Enum.find_index(lines, &(item(&1) == wanted)) do
        nil ->
          lines

        index ->
          List.update_at(lines, index, &String.replace(&1, "- [ ]", "- [x]", global: false))
      end
    end)
    |> Enum.join("\n")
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

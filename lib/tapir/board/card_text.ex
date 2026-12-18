defmodule Tapir.Board.CardText do
  @moduledoc """
  Breaks a card's text into the lines it is drawn in and works out the height
  they need, from the widths of the fonts' characters.

  Titles are Archivo medium, 14px; notes are IBM Plex Mono, 10.5px.
  """

  alias Tapir.Board.ChecklistItems

  @widths_path Path.expand("../../../priv/fonts/archivo_medium_widths.json", __DIR__)
  @external_resource @widths_path
  # character => width in thousandths of the font size
  @widths @widths_path
          |> File.read!()
          |> Jason.decode!()
          |> Map.new(fn {character, width} -> {String.to_integer(character), width} end)
  @unknown_width 600

  @title_size 14
  @title_line 18
  @title_max_lines 3
  @gate_max_lines 4
  @gate_text_width 116
  @gate_min_size 125
  @gate_growth 1.3
  @note_character 6.3
  @note_line 13
  @padding_side 14
  @padding_top 13
  # room the tick takes ahead of a title
  @tick_room 22
  # room a checklist item's box takes ahead of its text
  @check_room 15
  @note_indent 9

  @doc "The title and notes of a card or box drawn `width` wide, as lines."
  def lines(node, width) do
    text_width = width - @padding_side * 2

    %{
      title: wrap_title(title(node), text_width - @tick_room, @title_max_lines),
      details: note_lines(node.details, text_width - @note_indent),
      notes: note_lines(node.notes, text_width - @note_indent)
    }
  end

  def card_height(%{title: title, details: details, notes: notes}) do
    24 + length(title) * @title_line + note_height(details, 8) +
      note_height(notes, if(details == [], do: 8, else: 17))
  end

  defp note_height([], _gap), do: 0
  defp note_height(lines, gap), do: gap + length(lines) * @note_line

  @doc """
  Where the parts of a box's header sit: each note's top, and the header's
  height. A per-job note under a permanent one has a separator above it.
  """
  def header(%{title: title, details: details, notes: notes}) do
    title_base = @padding_top + 13 + (length(title) - 1) * @title_line
    details_top = title_base + 20
    notes_top = details_top + if(details == [], do: 0, else: length(details) * @note_line + 9)

    height =
      cond do
        notes != [] -> notes_top + 2 + (length(notes) - 1) * @note_line + 14
        details != [] -> details_top + 2 + (length(details) - 1) * @note_line + 14
        true -> title_base + 8
      end

    %{height: height, details_top: details_top, notes_top: notes_top}
  end

  @doc "A gate's label lines, and the diameter of the circle that holds them."
  def gate(node) do
    lines = wrap_title(title(node), @gate_text_width, @gate_max_lines)
    height = length(lines) * @title_line
    diagonal = :math.sqrt(@gate_text_width * @gate_text_width + height * height)
    {lines, max(@gate_min_size, ceil((diagonal + 20) * @gate_growth))}
  end

  defp title(%{description: "", id: id}), do: id
  defp title(%{description: description}), do: description

  @doc "Wraps a title at its spaces. Past `max_lines` the last one is cut short."
  def wrap_title(text, max_width, max_lines) do
    lines =
      text
      |> String.split()
      |> Enum.reduce([], fn
        word, [] ->
          [word]

        word, [line | lines] ->
          longer = line <> " " <> word
          if title_width(longer) <= max_width, do: [longer | lines], else: [word, line | lines]
      end)
      |> Enum.reverse()

    case Enum.split(lines, max_lines) do
      {[], []} -> [""]
      {lines, []} -> lines
      {kept, _rest} -> List.update_at(kept, -1, &shorten(&1, max_width))
    end
  end

  defp shorten(line, max_width) do
    if String.length(line) > 1 and title_width(line <> "…") > max_width,
      do: shorten(String.slice(line, 0..-2//1), max_width),
      else: line <> "…"
  end

  def title_width(text) do
    units =
      for <<character::utf8 <- text>>, reduce: 0 do
        sum -> sum + Map.get(@widths, character, @unknown_width)
      end

    units * @title_size / 1000
  end

  @doc """
  A note's lines: `text`, how far in it starts (`left`), and for the first
  line of a checklist item its `box`, with whether it is ticked and which line of the note it is on.
  """
  def note_lines("", _max_width), do: []

  def note_lines(note, max_width) do
    note
    |> String.split("\n")
    |> Enum.map(&String.replace(&1, "\t", "    "))
    |> Enum.with_index()
    |> Enum.flat_map(fn {line, index} ->
      case {String.trim(line), ChecklistItems.parse(line)} do
        {"", _} -> [%{text: "", left: 0, box: nil}]
        {_, nil} -> line |> wrap_note(max_width) |> Enum.map(&%{text: &1, left: 0, box: nil})
        {_, item} -> item_lines(item, index, max_width)
      end
    end)
  end

  defp item_lines({indent, mark, text}, index, max_width) do
    box_left = note_width(indent)
    left = box_left + @check_room

    [first | rest] =
      case wrap_note(text, max(20, max_width - left)) do
        [] -> [""]
        lines -> lines
      end

    [
      %{text: first, left: left, box: %{left: box_left, ticked: mark != " ", line: index}}
      | Enum.map(rest, &%{text: &1, left: left, box: nil})
    ]
  end

  # Breaks at the last space that fits; one long word is cut where it must be.
  # Later lines keep the first one's indent.
  defp wrap_note("", _max_width), do: []

  defp wrap_note(line, max_width) do
    if note_width(line) <= max_width do
      [line]
    else
      indent = String.length(line) - String.length(String.trim_leading(line, " "))
      fits = max(1, trunc((max_width + 1.0e-6) / @note_character))

      last_space =
        line
        |> String.slice(0, fits + 1)
        |> String.graphemes()
        |> Enum.with_index()
        |> Enum.reduce(-1, fn {character, index}, last ->
          if character == " ", do: index, else: last
        end)

      cut = if last_space <= indent, do: fits, else: last_space
      {first, rest} = String.split_at(line, cut)
      rest = String.trim_leading(rest, " ")
      [first | wrap_note(String.duplicate(" ", indent) <> rest, max_width)]
    end
  end

  defp note_width(text), do: String.length(text) * @note_character
end

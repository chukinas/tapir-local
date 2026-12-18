defmodule Tapir.Board.Search do
  @moduledoc """
  Finds words in what the board shows: names, permanent notes and notes,
  whatever their case.
  """

  @doc "The ids of the nodes holding `query`, left to right, then top to bottom."
  def hits(nodes, query) do
    case pattern(query) do
      nil ->
        []

      pattern ->
        nodes
        |> Enum.filter(fn node ->
          Enum.any?([node.description, node.details, node.notes], &(&1 =~ pattern))
        end)
        |> Enum.sort_by(&{&1.x, &1.y})
        |> Enum.map(& &1.id)
    end
  end

  @doc "Cuts a line of text into `{piece, match?}` pairs."
  def pieces(text, query) do
    case pattern(query) do
      nil ->
        [{text, false}]

      pattern ->
        pattern
        |> Regex.split(text, include_captures: true)
        |> Enum.with_index()
        |> Enum.map(fn {piece, index} -> {piece, rem(index, 2) == 1} end)
        |> Enum.reject(fn {piece, _match?} -> piece == "" end)
    end
  end

  @doc """
  The next (`1`) or previous (`-1`) hit, as `{index, id}`, going round at the
  ends. `at` is the hit last stepped to, or nil. When that one has left the
  hits, stepping carries on from where it was.
  """
  def step([], _at, _direction), do: nil
  def step(hits, nil, 1), do: {0, hd(hits)}
  def step(hits, nil, -1), do: step(hits, {0, nil}, -1)

  def step(hits, {index, id}, direction) do
    next =
      case Enum.find_index(hits, &(&1 == id)) do
        nil -> if direction == 1, do: index, else: index - 1
        here -> here + direction
      end

    next = Integer.mod(next, length(hits))
    {next, Enum.at(hits, next)}
  end

  defp pattern(query) do
    case String.trim(query || "") do
      "" -> nil
      words -> words |> Regex.escape() |> Regex.compile!("iu")
    end
  end
end

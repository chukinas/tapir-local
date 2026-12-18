defmodule Tapir.BidFile do
  @moduledoc "Reads bid files in tests."

  alias Tapir.Board.{Events, Json, Storage}

  def path(%Storage{bids_directory: directory}, name), do: Path.join(directory, name <> ".jsonl")

  @doc "The bid its events lead to, as plain maps and lists."
  def read(storage, name) do
    storage |> path(name) |> File.read!() |> Events.replay!() |> Json.encode() |> Jason.decode!()
  end

  @doc "The events themselves, without when they happened."
  def events(storage, name) do
    for line <- storage |> path(name) |> File.stream!() do
      line |> Jason.decode!() |> Map.drop(["id", "at"])
    end
  end
end

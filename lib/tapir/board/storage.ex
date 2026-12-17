defmodule Tapir.Board.Storage do
  @moduledoc """
  The checklist file and the folder of bid files on disk.

  A bid's name is its file name without `.jsonl`.
  """

  @extension ".jsonl"

  @enforce_keys [:checklist_path, :bids_directory]
  defstruct [:checklist_path, :bids_directory]

  def default, do: struct!(__MODULE__, Application.fetch_env!(:tapir, __MODULE__))

  @doc "Every bid's name and when it last changed, newest first."
  def list_bids(%__MODULE__{bids_directory: directory}) do
    with {:ok, files} <- File.ls(directory) do
      bids =
        for file <- files,
            Path.extname(file) == @extension,
            name = Path.basename(file, @extension),
            valid_name?(name),
            {:ok, %{type: :regular, mtime: changed_at}} <- [
              File.stat(Path.join(directory, file), time: :posix)
            ] do
          %{name: name, changed_at: DateTime.from_unix!(changed_at)}
        end

      {:ok, Enum.sort_by(bids, &{-DateTime.to_unix(&1.changed_at), &1.name})}
    else
      {:error, :enoent} -> {:ok, []}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  The path of a bid's file. Names Windows can't store, and names reaching
  outside the bids folder, are refused.
  """
  def bid_path(%__MODULE__{bids_directory: directory}, name) do
    if valid_name?(name),
      do: {:ok, Path.join(directory, name <> @extension)},
      else: {:error, :invalid_name}
  end

  defp valid_name?(name) do
    is_binary(name) and String.valid?(name) and byte_size(name) in 1..200 and
      name == String.trim(name) and
      not String.starts_with?(name, ".") and not String.ends_with?(name, ".") and
      not (name =~ ~r/[<>:"\/\\|?*\x00-\x1f]/) and
      not (name =~ ~r/\A(con|prn|aux|nul|com[0-9]|lpt[0-9])(\.|\z)/i)
  end

  def read(path), do: File.read(path)

  @doc "Writes a new bid file. An existing one is never overwritten, whatever its letter case."
  def create_bid(%__MODULE__{bids_directory: directory} = storage, name, text) do
    with {:ok, path} <- bid_path(storage, name),
         :ok <- File.mkdir_p(directory),
         {:ok, false} <- taken?(storage, name),
         :ok <- File.write(path, text, [:exclusive, :sync]) do
      :ok
    else
      {:ok, true} -> {:error, :already_exists}
      {:error, :eexist} -> {:error, :already_exists}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Gives a bid file a new name, never one another bid has, whatever its letter
  case. A change of letter case alone is allowed.
  """
  def rename_bid(%__MODULE__{} = storage, old, new) do
    with {:ok, from} <- bid_path(storage, old),
         {:ok, to} <- bid_path(storage, new) do
      cond do
        new == old ->
          :ok

        String.downcase(new) == String.downcase(old) ->
          # Windows folders tell names apart by more than case only.
          between = "#{from}.#{System.unique_integer([:positive])}.renaming"
          with :ok <- File.rename(from, between), do: File.rename(between, to)

        true ->
          case taken?(storage, new) do
            {:ok, false} -> File.rename(from, to)
            {:ok, true} -> {:error, :already_exists}
            error -> error
          end
      end
    end
  end

  defp taken?(%__MODULE__{bids_directory: directory}, name) do
    with {:ok, files} <- File.ls(directory) do
      {:ok, String.downcase(name <> @extension) in Enum.map(files, &String.downcase/1)}
    end
  end

  @doc "Whether the file still holds the text last read from it or written to it."
  def check_unchanged(path, expected) do
    case File.read(path) do
      {:ok, ^expected} -> :ok
      {:ok, _other} -> {:error, :changed_on_disk}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Adds to the end of a file, which must be there."
  def append(path, text) do
    with {:ok, _} <- File.stat(path), do: File.write(path, text, [:append, :sync])
  end

  @doc "Replaces a file in one step, so a crash leaves the old text or the new, never half."
  def replace(path, text) do
    temporary = "#{path}.#{System.unique_integer([:positive])}.tmp"

    with :ok <- File.write(temporary, text, [:sync]),
         :ok <- File.rename(temporary, path) do
      :ok
    else
      {:error, reason} ->
        File.rm(temporary)
        {:error, reason}
    end
  end
end

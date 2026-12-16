defmodule TapirWeb.BidLive do
  @moduledoc "One bid: its tasks on the board, or as a plain list, ticked off one by one."
  use TapirWeb, :live_view

  import TapirWeb.BoardComponents
  import TapirWeb.BoardMessages

  alias Tapir.Board
  alias Tapir.Board.{Layout, TaskList, View}

  @impl true
  def mount(%{"name" => name}, _session, socket) do
    case Board.open_bid(name) do
      {:ok, board} ->
        {:ok, assign(socket, page_title: name, board: board, hide_done: true, hide_snoozed: true)}

      {:error, reason} ->
        {:ok,
         socket
         |> put_flash(:error, "Couldn't open #{name}. #{message(reason)}")
         |> push_navigate(to: ~p"/")}
    end
  end

  @impl true
  def handle_params(_params, _uri, socket), do: {:noreply, show_bid(socket)}

  @impl true
  def handle_event("toggle_done", _params, socket) do
    {:noreply, socket |> update(:hide_done, &not/1) |> show_bid()}
  end

  def handle_event("toggle_snoozed", _params, socket) do
    {:noreply, socket |> update(:hide_snoozed, &not/1) |> show_bid()}
  end

  def handle_event("set_done", %{"uuid" => uuid, "done" => done}, socket) do
    case Board.set_done(socket.assigns.board, uuid, done == "true") do
      {:ok, board} -> {:noreply, socket |> clear_flash() |> assign(board: board) |> show_bid()}
      {:error, reason} -> {:noreply, put_flash(socket, :error, message(reason))}
    end
  end

  defp show_bid(socket) do
    %{board: %{document: document}, hide_done: hide_done, hide_snoozed: hide_snoozed} =
      socket.assigns

    view = View.new(document, hide_done: hide_done, hide_snoozed: hide_snoozed)
    sections = TaskList.sections(document)
    {done, total} = TaskList.progress(sections)

    assign(socket,
      sections: sections,
      done: done,
      total: total,
      finished_count: view.finished_count,
      snoozed_count: view.snoozed_count,
      board_layout: if(socket.assigns.live_action == :board, do: Layout.new(view))
    )
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} full_window={@live_action == :board}>
      <:bar>
        <h1 class="min-w-0 truncate font-semibold" title={@board.bid_name}>{@board.bid_name}</h1>
        <span :if={@total > 0} id="progress" class="text-sm whitespace-nowrap">
          {@done} of {@total} done
        </span>
        <span
          :if={@board_layout && @board_layout.loop?}
          id="loop-warning"
          class="badge badge-sm badge-error"
          title="Some links run in a circle, so the tasks on it can't be put in order"
        >
          contains a loop
        </span>
        <div class="ml-auto flex flex-wrap items-center gap-1">
          <%= if @live_action == :board do %>
            <.bar_button
              id="fit-next-up"
              phx-click={JS.dispatch("board:fit-next-up", to: "#board")}
              disabled={@board_layout.band == nil}
              title={
                if(@board_layout.band,
                  do: "Fit the Next Up Band to view",
                  else: "Nothing is outstanding — no Next Up Band to fit to"
                )
              }
            >
              Fit Next Up
            </.bar_button>
            <.bar_button
              :if={@finished_count > 0}
              id="toggle-done"
              phx-click="toggle_done"
              aria-pressed={to_string(!@hide_done)}
            >
              Completed tasks {if @hide_done, do: "hidden", else: "shown"}
            </.bar_button>
            <.bar_button
              :if={@snoozed_count > 0}
              id="toggle-snoozed"
              phx-click="toggle_snoozed"
              aria-pressed={to_string(!@hide_snoozed)}
            >
              Snoozed tasks {if @hide_snoozed, do: "hidden", else: "shown"}
            </.bar_button>
          <% end %>
          <.link
            patch={
              if(@live_action == :board,
                do: ~p"/bids/#{@board.bid_name}/list",
                else: ~p"/bids/#{@board.bid_name}"
              )
            }
            id="switch-view"
            class={bar_button_class()}
          >
            {if @live_action == :board, do: "List", else: "Board"}
          </.link>
        </div>
      </:bar>

      <p
        :if={@total == 0}
        id="no-tasks"
        class={["opacity-70", @live_action == :board && "p-8 text-center"]}
      >
        This bid has no tasks yet.
      </p>

      <.board :if={@live_action == :board and @board_layout.nodes != []} layout={@board_layout} />

      <section
        :for={section <- if(@live_action == :list, do: @sections, else: [])}
        :key={section.id}
        id={section.id}
        class="card bg-base-100 shadow-sm"
      >
        <div class="card-body gap-1 p-4">
          <h2 class="text-lg font-semibold">
            <.tick
              :if={section.box}
              uuid={section.box.uuid}
              done={section.done}
              disabled={section.derived}
              label={section.title}
            />
            <span :if={!section.box} class="px-2">{section.title}</span>
          </h2>
          <ul>
            <li :for={task <- section.tasks} :key={task.uuid}>
              <.tick
                uuid={task.uuid}
                done={task.done}
                label={task.description}
                snooze_until={task.snooze_until}
              />
            </li>
          </ul>
        </div>
      </section>
    </Layouts.app>
    """
  end

  attr :rest, :global, include: ~w(disabled)
  slot :inner_block, required: true

  defp bar_button(assigns) do
    ~H"""
    <button type="button" class={bar_button_class()} {@rest}>{render_slot(@inner_block)}</button>
    """
  end

  defp bar_button_class do
    "btn btn-sm btn-ghost border-0 font-normal text-white shadow-none hover:bg-white/15 " <>
      "aria-pressed:bg-primary disabled:text-white/40"
  end

  attr :uuid, :string, required: true
  attr :done, :boolean, required: true
  attr :label, :string, required: true
  attr :disabled, :boolean, default: false
  attr :snooze_until, :string, default: nil

  # A button rather than an input, so it only ever shows what was saved.
  defp tick(assigns) do
    ~H"""
    <button
      id={"tick-" <> @uuid}
      type="button"
      role="checkbox"
      aria-checked={to_string(@done)}
      disabled={@disabled}
      title={@disabled && "Every task in this group is done"}
      phx-click="set_done"
      phx-value-uuid={@uuid}
      phx-value-done={to_string(!@done)}
      class="flex w-full items-start gap-3 rounded-field px-2 py-1.5 text-left enabled:cursor-pointer enabled:hover:bg-base-200"
    >
      <span
        class="checkbox checkbox-sm checkbox-success mt-0.5"
        aria-checked={to_string(@done)}
        aria-hidden="true"
      />
      <span class={["min-w-0 grow break-words", @done && "line-through opacity-60"]}>
        {if @label == "", do: "(no description)", else: @label}
      </span>
      <span :if={@snooze_until} class="badge badge-sm badge-ghost mt-1 whitespace-nowrap">
        Snoozed until {@snooze_until}
      </span>
    </button>
    """
  end
end

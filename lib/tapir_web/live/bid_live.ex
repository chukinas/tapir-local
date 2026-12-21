defmodule TapirWeb.BidLive do
  @moduledoc """
  One bid: its tasks on the board, where they are edited, or as a plain list
  to tick off. Every change saves at once.
  """
  use TapirWeb, :live_view

  import TapirWeb.BoardComponents
  import TapirWeb.BoardMessages
  import TapirWeb.EditComponents

  alias Tapir.Board
  alias Tapir.Board.{Document, Edits, Layout, Search, Task, TaskList, TunnelVision, View}

  # How many tasks, and how many tags, the link bar offers at once.
  @hits 8

  @impl true
  def mount(%{"name" => name}, _session, socket) do
    # Often enough to catch midnight, even one the computer slept through.
    if connected?(socket), do: :timer.send_interval(30_000, :wake)

    case Board.open_bid(name) do
      {:ok, board} ->
        {:ok,
         socket
         |> assign(page_title: name, board: board, hide_done: true, hide_snoozed: true)
         |> assign(permanent: false, status: "", query: "", width_resets: 0, renaming: false)
         |> assign(tunnel_vision_pick: [], tunnel_vision_picking: nil, tunnel_vision_open: false)
         |> assign(group_tunnel_vision: nil, tunnel_vision_last: nil)
         |> assign(search: nil, search_hits: [], search_at: nil)
         |> select_nothing()}

      {:error, reason} ->
        {:ok,
         socket
         |> put_flash(:error, "Couldn't open #{name}. #{message(reason)}")
         |> push_navigate(to: ~p"/")}
    end
  end

  # `selected` is a task's uuid, `selected_link` a link's ends and
  # `selected_group` a temporary group's name. `picking` is
  # under way while the next click names a task's neighbour or its box.
  # `fresh` is the task just added, until it is named.
  defp select_nothing(socket) do
    assign(socket,
      selected: nil,
      selected_link: nil,
      selected_group: nil,
      picking: nil,
      fresh: nil,
      armed: false,
      snoozing: false,
      parking: nil,
      tags: nil,
      show_details: false
    )
  end

  defp select(socket, uuid), do: socket |> select_nothing() |> assign(selected: uuid)

  @impl true
  def handle_params(_params, _uri, socket) do
    {:noreply, socket |> select_nothing() |> assign(search: nil, search_at: nil) |> show_bid()}
  end

  ## Views

  @impl true
  def handle_event("toggle_done", _params, socket) do
    {:noreply, socket |> update(:hide_done, &not/1) |> show_bid()}
  end

  def handle_event("toggle_snoozed", _params, socket) do
    {:noreply, socket |> update(:hide_snoozed, &not/1) |> show_bid()}
  end

  def handle_event("toggle_permanent", _params, socket) do
    permanent? = not socket.assigns.permanent and not socket.assigns.board.from_scratch

    status =
      if permanent?,
        do: "Permanent mode: new tasks and links join the checklist for every bid.",
        else: "Temporary mode: new tasks and links belong to this job only."

    {:noreply, assign(socket, permanent: permanent?, status: status)}
  end

  ## Searching the board

  # `search` is the text in the search card, or nil while the card is away.
  def handle_event("open_search", _params, socket) do
    open? = socket.assigns.live_action == :board and socket.assigns.picking == nil
    {:noreply, if(open?, do: update(socket, :search, &(&1 || "")), else: socket)}
  end

  def handle_event("close_search", _params, socket), do: {:noreply, close_search(socket)}

  def handle_event("search_board", %{"search" => search}, %{assigns: %{search: open}} = socket)
      when open != nil do
    {:noreply, socket |> assign(search: search, search_at: nil) |> assign_search_hits()}
  end

  # A last keystroke can arrive after the card has closed.
  def handle_event("search_board", _params, socket), do: {:noreply, socket}

  # The box sends its own text, which may be ahead of the last one sent.
  def handle_event("step_search", %{"direction" => direction} = params, socket)
      when direction in [1, -1] do
    %{search: search, search_at: at} = socket.assigns
    typed = params["search"] || search
    at = if typed == search, do: at
    socket = socket |> assign(search: typed) |> assign_search_hits()

    case Search.step(socket.assigns.search_hits, at, direction) do
      nil ->
        {:noreply, assign(socket, search_at: nil)}

      {_index, uuid} = at ->
        {:noreply, socket |> assign(search_at: at) |> push_event("centre", %{uuid: uuid})}
    end
  end

  ## Selecting

  # While picking for Tunnel Vision, a click adds a task to the pick or takes
  # it back out. A third task opens the screen.
  def handle_event(
        "select",
        %{"uuid" => uuid},
        %{assigns: %{tunnel_vision_picking: pick}} = socket
      )
      when pick != nil do
    if TunnelVision.pickable?(socket.assigns.board.document, uuid) do
      pick = TunnelVision.toggle(pick, uuid)

      if length(pick) == TunnelVision.most(),
        do: {:noreply, open_tunnel_vision(socket, pick)},
        else: {:noreply, socket |> assign(tunnel_vision_picking: pick) |> show_bid()}
    else
      {:noreply, socket}
    end
  end

  # While picking, a click names the task to link to, or the box.
  def handle_event("select", %{"uuid" => uuid}, %{assigns: %{picking: %{} = picking}} = socket) do
    {:noreply, pick(socket, picking, uuid)}
  end

  def handle_event("select", %{"uuid" => uuid}, socket) do
    selected = if socket.assigns.selected == uuid, do: nil, else: uuid
    {:noreply, socket |> select(selected) |> show_bid()}
  end

  def handle_event(
        "select_link",
        _params,
        %{assigns: %{tunnel_vision_picking: [_ | _]}} = socket
      ),
      do: {:noreply, socket}

  def handle_event("select_link", _params, %{assigns: %{tunnel_vision_picking: []}} = socket),
    do: {:noreply, socket}

  def handle_event("select_link", %{"to" => to} = params, %{assigns: %{picking: nil}} = socket) do
    {:noreply,
     socket |> select_nothing() |> assign(selected_link: link_ends(params, to)) |> show_bid()}
  end

  def handle_event("select_link", _params, socket), do: {:noreply, socket}

  def handle_event(
        "select_group",
        _params,
        %{assigns: %{tunnel_vision_picking: picking}} = socket
      )
      when picking != nil,
      do: {:noreply, socket}

  def handle_event("select_group", %{"group" => name}, %{assigns: %{picking: nil}} = socket) do
    name = if socket.assigns.selected_group != name, do: name
    {:noreply, socket |> select_nothing() |> assign(selected_group: name) |> show_bid()}
  end

  def handle_event("select_group", _params, socket), do: {:noreply, socket}

  def handle_event("deselect", _params, socket) do
    {:noreply, socket |> select_nothing() |> show_bid()}
  end

  # Closes what's open, innermost first. A task just added goes with it.
  def handle_event("escape", _params, socket) do
    case socket.assigns do
      %{renaming: true} ->
        {:noreply, socket |> clear_flash() |> assign(renaming: false)}

      # the screen closes itself, as a dialog does
      %{tunnel_vision_open: true} ->
        {:noreply, socket}

      %{tunnel_vision_picking: picking} when picking != nil ->
        {:noreply, socket |> assign(tunnel_vision_picking: nil) |> show_bid()}

      %{tags: tags} when tags != nil ->
        {:noreply, assign(socket, tags: nil)}

      %{snoozing: true} ->
        {:noreply, assign(socket, snoozing: false)}

      %{parking: parking} when parking != nil ->
        {:noreply, assign(socket, parking: nil)}

      %{picking: %{uuid: uuid}} ->
        {:noreply, socket |> select(uuid) |> show_bid()}

      %{fresh: fresh} when fresh != nil ->
        {:noreply, socket |> select_nothing() |> undo("")}

      %{
        selected: nil,
        selected_link: nil,
        selected_group: nil,
        search: nil,
        group_tunnel_vision: uuid
      }
      when uuid != nil ->
        {:noreply, close_group_tunnel_vision(socket)}

      %{selected: nil, selected_link: nil, selected_group: nil} ->
        {:noreply, close_search(socket)}

      _ ->
        {:noreply, socket |> select_nothing() |> show_bid()}
    end
  end

  def handle_event("show_selected", _params, socket) do
    uuid = socket.assigns.selected
    socket = socket |> assign(hide_snoozed: false) |> show_bid()

    socket =
      if uuid in socket.assigns.drawn,
        do: socket,
        else: socket |> assign(hide_done: false) |> show_bid()

    {:noreply, push_event(socket, "centre", %{uuid: uuid})}
  end

  ## Adding

  def handle_event("add_task", _params, %{assigns: %{live_action: :board}} = socket) do
    task = new_task(socket, "New task")

    {:noreply,
     edit(socket, &Edits.add_task(&1, task), fn socket ->
       socket
       |> select(task.uuid)
       |> assign(fresh: task.uuid, status: "Task added. Type its name.")
       |> push_event("centre", %{uuid: task.uuid})
     end)}
  end

  def handle_event("add_task", _params, socket), do: {:noreply, socket}

  def handle_event("add_inside", %{"uuid" => uuid, "name" => name}, socket) do
    if String.trim(name) == "" do
      {:noreply, socket}
    else
      task = new_task(socket, name)

      change = fn document ->
        document |> Edits.add_task(task) |> Edits.set_group(task.uuid, uuid)
      end

      {:noreply,
       edit(socket, change, &assign(&1, status: "Added #{name(&1, task.uuid)} to the box."))}
    end
  end

  # Until its name is saved, Escape takes a new task away again.
  def handle_event("keep_fresh", _params, socket), do: {:noreply, assign(socket, fresh: nil)}

  ## Tunnel Vision

  # The bar's button starts picking, with the remembered pick, or stops it. It
  # closes Group Tunnel Vision.
  def handle_event("tunnel_vision_button", _params, socket) do
    case socket.assigns do
      %{group_tunnel_vision: uuid} when uuid != nil ->
        {:noreply, close_group_tunnel_vision(socket)}

      %{tunnel_vision_picking: picking} when picking != nil ->
        {:noreply, socket |> assign(tunnel_vision_picking: nil) |> show_bid()}

      %{board: %{document: document}, tunnel_vision_pick: pick} ->
        {:noreply,
         socket
         |> select_nothing()
         |> close_search()
         |> assign(tunnel_vision_picking: TunnelVision.keep(document, pick))
         |> assign(status: "Click up to three tasks for Tunnel Vision.")
         |> show_bid()}
    end
  end

  def handle_event(
        "tunnel_vision_start",
        _params,
        %{assigns: %{tunnel_vision_picking: [_ | _] = pick}} = socket
      ),
      do: {:noreply, open_tunnel_vision(socket, pick)}

  def handle_event("tunnel_vision_start", _params, socket), do: {:noreply, socket}

  # The task card's button, and T: a task opens the screen, a box Group Tunnel
  # Vision.
  def handle_event("tunnel_vision_task", %{"uuid" => uuid}, socket) do
    {:noreply, tunnel_vision_on(socket, uuid)}
  end

  # T with nothing selected opens the Tunnel Vision opened last.
  def handle_event("tunnel_vision_key", _params, %{assigns: %{live_action: :board}} = socket) do
    %{board: %{document: document}, selected: selected} = socket.assigns

    cond do
      socket.assigns.tunnel_vision_open or socket.assigns.tunnel_vision_picking != nil ->
        {:noreply, socket}

      selected ->
        {:noreply, tunnel_vision_on(socket, selected)}

      socket.assigns.tunnel_vision_last == :screen and
          TunnelVision.keep(document, socket.assigns.tunnel_vision_pick) != [] ->
        {:noreply, open_tunnel_vision(socket, socket.assigns.tunnel_vision_pick)}

      match?({:group, _}, socket.assigns.tunnel_vision_last) ->
        {:group, uuid} = socket.assigns.tunnel_vision_last
        {:noreply, open_group_tunnel_vision(socket, uuid)}

      true ->
        {:noreply, socket}
    end
  end

  def handle_event("tunnel_vision_key", _params, socket), do: {:noreply, socket}

  def handle_event("close_group_tunnel_vision", _params, socket),
    do: {:noreply, close_group_tunnel_vision(socket)}

  # The screen closed itself, by its ×, Escape or the server's asking. What is
  # in the scratchpad is saved as a task first.
  def handle_event("tunnel_vision_closed", params, socket) do
    socket = save_scratchpad(socket, params["scratchpad"] || "")

    {:noreply,
     socket |> assign(tunnel_vision_open: false) |> remember_tunnel_vision() |> show_bid()}
  end

  def handle_event("tunnel_vision_done", %{"uuid" => uuid, "done" => done}, socket) do
    done? = done == "true"

    {:noreply,
     edit(socket, &Document.set_done(&1, uuid, done?), fn socket ->
       document = socket.assigns.board.document
       pick = TunnelVision.after_done(document, socket.assigns.tunnel_vision_pick, uuid, done?)
       socket = socket |> assign(tunnel_vision_pick: pick) |> remember_tunnel_vision()

       # the last open task done ends the session, and its pick
       if done? and Enum.all?(TunnelVision.stacked(document, pick), & &1.done),
         do: close_tunnel_vision(socket, []),
         else: socket
     end)}
  end

  def handle_event("tunnel_vision_move", %{"uuid" => uuid, "by" => by}, socket) do
    by = if by == "-1", do: -1, else: 1
    %{board: %{document: document}, tunnel_vision_pick: pick} = socket.assigns

    {:noreply,
     socket
     |> assign(tunnel_vision_pick: TunnelVision.move(document, pick, uuid, by))
     |> remember_tunnel_vision()}
  end

  def handle_event("tunnel_vision_drop", %{"uuid" => uuid}, socket) do
    pick = List.delete(socket.assigns.tunnel_vision_pick, uuid)

    if TunnelVision.keep(socket.assigns.board.document, pick) == [],
      do: {:noreply, close_tunnel_vision(socket, pick)},
      else: {:noreply, socket |> assign(tunnel_vision_pick: pick) |> remember_tunnel_vision()}
  end

  def handle_event("save_scratchpad", %{"scratchpad" => text}, socket),
    do: {:noreply, save_scratchpad(socket, text)}

  # What the browser remembers of this bid's Tunnel Vision, once the page opens.
  def handle_event("tunnel_vision_restore", params, socket) do
    document = socket.assigns.board.document
    pick = TunnelVision.keep(document, List.wrap(params["pick"]) |> Enum.filter(&is_binary/1))

    last =
      case params["last"] do
        "screen" -> :screen
        %{"group" => uuid} when is_binary(uuid) -> {:group, uuid}
        _ -> nil
      end

    socket = assign(socket, tunnel_vision_pick: pick, tunnel_vision_last: last)

    if params["open"] == true and pick != [] and socket.assigns.live_action == :board,
      do: {:noreply, open_tunnel_vision(socket, pick)},
      else: {:noreply, socket}
  end

  ## The bid's name

  def handle_event("start_rename", _params, socket),
    do: {:noreply, assign(socket, renaming: true)}

  def handle_event("cancel_rename", _params, socket),
    do: {:noreply, socket |> clear_flash() |> assign(renaming: false)}

  def handle_event("rename", %{"name" => name}, socket) do
    case Board.rename(socket.assigns.board, name) do
      {:ok, %{bid_name: same}} when same == socket.assigns.board.bid_name ->
        {:noreply, socket |> clear_flash() |> assign(renaming: false)}

      {:ok, board} ->
        path =
          if socket.assigns.live_action == :board,
            do: ~p"/bids/#{board.bid_name}",
            else: ~p"/bids/#{board.bid_name}/list"

        {:noreply,
         socket
         |> clear_flash()
         |> assign(board: board, renaming: false, page_title: board.bid_name)
         |> assign(status: "Renamed the bid to #{board.bid_name}.")
         |> remember_tunnel_vision(socket.assigns.board.bid_name)
         |> push_patch(to: path, replace: true)}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Not renamed. #{message(reason)}")}
    end
  end

  ## Temporary groups

  # The button opens the list of groups, then the field for a new one, then
  # closes both.
  def handle_event("step_parking", _params, socket) do
    next = %{nil => :list, :list => :new, :new => nil}
    {:noreply, socket |> update(:parking, &next[&1]) |> assign(armed: false)}
  end

  # The group it is in already takes it back out.
  def handle_event("park", %{"uuid" => uuid, "group" => group}, socket) do
    task = Edits.task(socket.assigns.board.document, uuid)
    group = if task && task.temporary_group != group, do: group
    {:noreply, park(socket, uuid, group)}
  end

  def handle_event("park_in_new", %{"uuid" => uuid, "group" => group}, socket) do
    if String.trim(group) == "",
      do: {:noreply, socket},
      else: {:noreply, park(socket, uuid, group)}
  end

  def handle_event("add_to_group", %{"group" => group}, %{assigns: %{picking: nil}} = socket) do
    task = %Task{
      uuid: Edits.new_uuid(),
      description: "New task",
      temporary: true,
      temporary_group: group
    }

    {:noreply,
     edit(socket, &Edits.add_task(&1, task), fn socket ->
       socket
       |> select(task.uuid)
       |> assign(fresh: task.uuid, status: "Task added to #{group}. Type its name.")
       |> push_event("centre", %{uuid: task.uuid})
     end)}
  end

  def handle_event("add_to_group", _params, socket), do: {:noreply, socket}

  def handle_event("set_group_column", %{"group" => group} = params, socket) do
    column = if params["column"] in ["before", "next", "after"], do: params["column"]
    {:noreply, edit(socket, &Edits.set_temporary_group_column(&1, group, column))}
  end

  # The name box sends the group's old name as its uuid.
  def handle_event("set_text", %{"field" => "group-name", "uuid" => old, "value" => new}, socket) do
    new = new |> String.split() |> Enum.join(" ")

    {:noreply,
     edit(socket, &Edits.rename_temporary_group(&1, old, new), fn socket ->
       # leaving the box by clicking elsewhere may have closed the panel
       if socket.assigns.selected_group == old,
         do: assign(socket, selected_group: new, status: "Renamed the group."),
         else: socket
     end)}
  end

  ## Editing the selected task

  def handle_event("set_done", %{"uuid" => uuid, "done" => done} = params, socket) do
    done? = done == "true"

    socket =
      edit(socket, &Document.set_done(&1, uuid, done?), fn socket ->
        assign(socket,
          status: if(done?, do: "Completed ", else: "Reopened ") <> name(socket, uuid)
        )
      end)

    {:noreply, if(is_map_key(params, "keep"), do: socket, else: deselect_hidden(socket, uuid))}
  end

  ## Snoozing

  # The task's buttons give way to the snooze row, and come back.
  def handle_event("open_snooze", _params, socket) do
    {:noreply, assign(socket, snoozing: true, armed: false)}
  end

  def handle_event("close_snooze", _params, socket),
    do: {:noreply, assign(socket, snoozing: false)}

  def handle_event("snooze", %{"uuid" => uuid, "days" => days}, socket) do
    case Integer.parse(String.trim(days)) do
      {days, ""} when days > 0 ->
        days = min(days, Edits.longest_snooze())

        {:noreply,
         socket
         |> edit(&Edits.snooze(&1, uuid, days), fn socket ->
           until = wake_day(Edits.task(socket.assigns.board.document, uuid).snooze_until)

           assign(socket,
             snoozing: false,
             status: "Snoozed #{name(socket, uuid)} until #{until}. Ctrl+Z to undo."
           )
         end)
         |> deselect_hidden(uuid)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("end_snooze", %{"uuid" => uuid}, socket) do
    {:noreply,
     edit(
       socket,
       &Edits.end_snooze(&1, uuid),
       &assign(&1, snoozing: false, status: "Woke #{name(&1, uuid)}.")
     )}
  end

  def handle_event("set_text", %{"uuid" => uuid, "field" => field, "value" => value}, socket) do
    change =
      case field do
        "description" -> &Edits.set_description(&1, uuid, value)
        "notes" -> &Edits.set_notes(&1, uuid, value)
        "details" -> &Edits.set_details(&1, uuid, value)
      end

    {:noreply, edit(socket, change, &assign(&1, status: "Saved."))}
  end

  def handle_event("toggle_item", %{"uuid" => uuid, "field" => field, "line" => line}, socket) do
    field = if field == "details", do: :details, else: :notes
    {:noreply, edit(socket, &Edits.toggle_item(&1, uuid, field, String.to_integer(line)))}
  end

  def handle_event("set_hide_when_cleared", %{"uuid" => uuid, "on" => on}, socket) do
    {:noreply, edit(socket, &Edits.set_hide_when_cleared(&1, uuid, on == "true"))}
  end

  def handle_event("set_temporary", %{"uuid" => uuid, "on" => on}, socket) do
    {:noreply, edit(socket, &Edits.set_temporary(&1, uuid, on == "true"))}
  end

  def handle_event("set_gate", %{"uuid" => uuid, "gate" => gate}, socket) do
    {:noreply, edit(socket, &Edits.set_gate(&1, uuid, gate == "true"))}
  end

  # Saved a moment after each arrow click or keystroke. A box emptied to type
  # a new number waits for it.
  def handle_event("set_width", %{"width" => ""}, socket), do: {:noreply, socket}

  def handle_event("set_width", %{"uuid" => uuid, "width" => width}, socket) do
    case Integer.parse(width) do
      {width, ""} when width > 0 -> {:noreply, edit(socket, &Edits.set_width(&1, uuid, width))}
      _ -> {:noreply, show_width(socket)}
    end
  end

  # A box left empty goes back to the width the task has.
  def handle_event("left_width", %{"value" => ""}, socket), do: {:noreply, show_width(socket)}
  def handle_event("left_width", _params, socket), do: {:noreply, socket}

  # A card dropped on a box goes in it; on empty board, out of the box it is
  # in. A temporary group's box is named by its id.
  def handle_event("drop_in_group", %{"uuid" => uuid} = params, socket) do
    task = Edits.task(socket.assigns.board.document, uuid)

    case {task, params["box"]} do
      {nil, _} ->
        {:noreply, socket}

      {%{temporary_group: nil, group: nil}, nil} ->
        {:noreply, socket}

      {%{temporary_group: nil}, nil} ->
        {:noreply, edit(socket, &Edits.set_group(&1, uuid, nil), &dropped(&1, uuid, nil))}

      {_task, nil} ->
        {:noreply, park(socket, uuid, nil)}

      {%{temporary_group: name}, "temporary-group:" <> name} ->
        {:noreply, socket}

      {_task, "temporary-group:" <> name} ->
        {:noreply, park(socket, uuid, name)}

      {%{temporary_group: nil, group: box}, box} ->
        {:noreply, socket}

      {_task, box} ->
        # out of a temporary group and into the box, as one step
        change = fn document ->
          with %{} = document <- Edits.park(document, uuid, nil),
               do: Edits.set_group(document, uuid, box)
        end

        {:noreply, edit(socket, change, &dropped(&1, uuid, box))}
    end
  end

  def handle_event("leave_box", %{"uuid" => uuid}, socket) do
    {:noreply, edit(socket, &Edits.set_group(&1, uuid, nil))}
  end

  def handle_event("add_permanent_note", _params, socket) do
    {:noreply, assign(socket, show_details: true)}
  end

  # A tag taken off stays on offer until the picker closes.
  def handle_event("open_tags", _params, socket) do
    {:noreply, assign(socket, tags: Edits.tags(socket.assigns.board.document))}
  end

  def handle_event("close_tags", _params, socket), do: {:noreply, assign(socket, tags: nil)}

  def handle_event("toggle_tag", %{"tag" => tag}, %{assigns: %{selected: uuid}} = socket) do
    change = fn document ->
      task = Edits.task(document, uuid)

      if task && tag in task.tags,
        do: Edits.remove_tag(document, uuid, tag),
        else: Edits.add_tag(document, uuid, tag)
    end

    {:noreply, edit(socket, change)}
  end

  def handle_event("add_tag", %{"tag" => tag}, %{assigns: %{selected: uuid}} = socket) do
    {:noreply,
     edit(socket, &Edits.add_tag(&1, uuid, tag), fn socket ->
       tags = (socket.assigns.tags || []) ++ Edits.tags(socket.assigns.board.document)
       assign(socket, tags: tags |> Enum.uniq() |> Enum.sort_by(&String.downcase/1))
     end)}
  end

  ## Picking a neighbour or a box

  def handle_event("pick", %{"kind" => kind}, %{assigns: %{selected: uuid}} = socket)
      when is_binary(uuid) do
    kind = %{"before" => :before, "after" => :after, "box" => :box}[kind]

    {:noreply,
     socket
     |> select_nothing()
     |> assign(picking: %{kind: kind, uuid: uuid}, query: "")
     |> show_bid()}
  end

  def handle_event("search", %{"query" => query}, socket) do
    {:noreply, assign(socket, query: query)}
  end

  def handle_event("pick_tag", %{"tag" => tag}, %{assigns: %{picking: %{uuid: uuid}}} = socket) do
    temporary? = not socket.assigns.permanent

    {:noreply,
     edit(socket, &Edits.add_tag_link(&1, uuid, tag, temporary?), fn socket ->
       socket
       |> select(uuid)
       |> assign(status: "Linked the tag “#{tag}” to #{name(socket, uuid)}.")
     end)}
  end

  def handle_event("create_picked", %{"query" => query}, socket) do
    %{picking: picking, permanent: permanent?} = socket.assigns

    if picking == nil or String.trim(query) == "" do
      {:noreply, socket}
    else
      %{kind: kind, uuid: uuid} = picking
      task = new_task(socket, query)

      change = fn document ->
        if kind == :box,
          do: document |> Edits.add_task(task) |> Edits.set_group(uuid, task.uuid),
          else: Edits.add_linked_task(document, task, uuid, kind, not permanent?)
      end

      {:noreply,
       edit(socket, change, fn socket ->
         socket
         |> select(task.uuid)
         |> assign(status: "Added #{name(socket, task.uuid)}.")
         |> push_event("centre", %{uuid: task.uuid})
       end)}
    end
  end

  ## Links

  def handle_event("remove_link", %{"to" => to} = params, socket) do
    {:noreply,
     edit(
       socket,
       &Edits.remove_link(&1, link_ends(params, to)),
       &assign(&1, status: "Deleted the link.")
     )}
  end

  def handle_event("set_link_temporary", %{"on" => on}, socket) do
    ends = socket.assigns.selected_link
    {:noreply, edit(socket, &Edits.set_link_temporary(&1, ends, on == "true"))}
  end

  ## Deleting and undoing

  # The button's first click arms it, the second deletes.
  def handle_event("delete_clicked", _params, %{assigns: %{armed: false}} = socket) do
    {:noreply, assign(socket, armed: true)}
  end

  def handle_event("delete_clicked", _params, socket), do: {:noreply, delete_selected(socket)}

  # The Delete key acts only on what is on the board.
  def handle_event("delete_selected", _params, socket) do
    %{selected: uuid, selected_link: ends, drawn: drawn} = socket.assigns

    if ends != nil or uuid in drawn,
      do: {:noreply, delete_selected(socket)},
      else: {:noreply, socket}
  end

  def handle_event("undo", _params, socket),
    do: {:noreply, undo(socket, "Undid the last change.")}

  defp delete_selected(%{assigns: %{selected_link: ends}} = socket) when ends != nil do
    edit(socket, &Edits.remove_link(&1, ends), fn socket ->
      socket |> select_nothing() |> assign(status: "Deleted the link. Ctrl+Z to undo.")
    end)
  end

  defp delete_selected(%{assigns: %{selected: uuid}} = socket) when is_binary(uuid) do
    name = name(socket, uuid)

    edit(socket, &Edits.delete(&1, uuid), fn socket ->
      socket |> select_nothing() |> assign(status: "Deleted #{name}. Ctrl+Z to undo.")
    end)
  end

  defp delete_selected(socket), do: socket

  defp undo(%{assigns: %{board: %{history: []}}} = socket, _status) do
    assign(socket, status: "Nothing left to undo.")
  end

  defp undo(socket, status) do
    case Board.undo(socket.assigns.board) do
      {:ok, board} ->
        socket |> clear_flash() |> assign(board: board, fresh: nil, status: status) |> show_bid()

      {:error, :changed_on_disk} ->
        put_flash(
          socket,
          :error,
          "Can't undo: something else changed the files since. Reload the page to see them."
        )

      {:error, reason} ->
        put_flash(socket, :error, message(reason))
    end
  end

  # At midnight, what was snoozed until then comes back.
  @impl true
  def handle_info(:wake, socket) do
    case Board.wake(socket.assigns.board) do
      {_board, 0} ->
        {:noreply, socket}

      {board, count} ->
        {:noreply,
         socket
         |> assign(board: board)
         |> put_flash(:info, "#{Edits.count(count, "snoozed task")} woke up.")
         |> show_bid()}
    end
  end

  ## Helpers

  defp dropped(socket, uuid, nil),
    do: assign(socket, status: "Took #{name(socket, uuid)} out of its box.")

  defp dropped(socket, uuid, box),
    do: assign(socket, status: "Put #{name(socket, uuid)} inside #{name(socket, box)}.")

  defp park(socket, uuid, group) do
    edit(socket, &Edits.park(&1, uuid, group), fn socket ->
      status =
        if group,
          do: "Parked #{name(socket, uuid)} in #{group}.",
          else: "Took #{name(socket, uuid)} out of its group."

      assign(socket, parking: nil, status: status)
    end)
  end

  defp open_tunnel_vision(socket, pick) do
    socket
    |> select_nothing()
    |> close_search()
    |> assign(tunnel_vision_picking: nil, group_tunnel_vision: nil, tunnel_vision_open: true)
    |> assign(tunnel_vision_pick: pick, tunnel_vision_last: :screen, status: "")
    |> remember_tunnel_vision()
    |> show_bid()
  end

  # The screen is a dialog: it is asked to close, so it can hand over the
  # scratchpad. `pick` is what remains of the pick.
  defp close_tunnel_vision(socket, pick) do
    socket
    |> assign(tunnel_vision_pick: pick)
    |> remember_tunnel_vision()
    |> push_event("tunnel_vision_close", %{})
  end

  defp tunnel_vision_on(socket, uuid) do
    document = socket.assigns.board.document

    cond do
      TunnelVision.pickable?(document, uuid) ->
        open_tunnel_vision(
          socket,
          TunnelVision.put_first(
            TunnelVision.keep(document, socket.assigns.tunnel_vision_pick),
            uuid
          )
        )

      TunnelVision.group?(document, uuid) ->
        open_group_tunnel_vision(socket, uuid)

      true ->
        socket
    end
  end

  defp open_group_tunnel_vision(socket, uuid) do
    if TunnelVision.group?(socket.assigns.board.document, uuid) do
      socket
      |> select_nothing()
      |> assign(group_tunnel_vision: uuid, tunnel_vision_last: {:group, uuid})
      |> assign(tunnel_vision_picking: nil, status: "Tunnel Vision on #{name(socket, uuid)}.")
      |> remember_tunnel_vision()
      |> show_bid()
      |> push_event("fit", %{})
    else
      socket
    end
  end

  defp close_group_tunnel_vision(socket) do
    socket
    |> select_nothing()
    |> assign(group_tunnel_vision: nil)
    |> show_bid()
    |> push_event("fit", %{})
  end

  defp save_scratchpad(socket, text) do
    if String.trim(text) == "" do
      socket
    else
      task = TunnelVision.scratchpad_task(String.trim_trailing(text), NaiveDateTime.local_now())

      socket
      |> edit(
        &Edits.add_task(&1, task),
        &assign(&1, status: "Saved the scratchpad as #{task.description}.")
      )
      |> push_event("scratchpad_saved", %{})
    end
  end

  # The browser keeps it, by bid name. `old_name` is forgotten.
  defp remember_tunnel_vision(socket, old_name \\ nil) do
    %{board: board, tunnel_vision_pick: pick, tunnel_vision_last: last} = socket.assigns

    value = %{
      pick: pick,
      open: socket.assigns.tunnel_vision_open,
      last:
        case last do
          :screen -> "screen"
          {:group, uuid} -> %{group: uuid}
          nil -> nil
        end
    }

    push_event(socket, "tunnel_vision_remember", %{
      name: board.bid_name,
      value: value,
      forget: old_name
    })
  end

  # A task just taken off the board takes its details with it.
  defp deselect_hidden(%{assigns: %{selected: uuid, drawn: drawn}} = socket, uuid) do
    if uuid in drawn, do: socket, else: socket |> select_nothing() |> show_bid()
  end

  defp deselect_hidden(socket, _uuid), do: socket

  defp close_search(socket), do: assign(socket, search: nil, search_hits: [], search_at: nil)

  defp assign_search_hits(%{assigns: %{board_layout: layout, search: search}} = socket) do
    assign(socket, search_hits: if(layout, do: Search.hits(layout.nodes, search), else: []))
  end

  # Makes a change, saves it and draws the board again. `then` runs on success.
  # A new box in its place shows the width the task still has.
  defp show_width(socket), do: update(socket, :width_resets, &(&1 + 1))

  defp edit(socket, change, then \\ & &1) do
    case Board.edit(socket.assigns.board, change) do
      {:ok, board} ->
        socket
        |> clear_flash()
        |> assign(board: board, fresh: nil, armed: false, status: "")
        |> then.()
        |> show_bid()

      {:error, reason} ->
        put_flash(socket, :error, message(reason))
    end
  end

  defp pick(socket, %{kind: :box, uuid: uuid}, box) do
    edit(socket, &Edits.set_group(&1, uuid, box), fn socket ->
      socket
      |> select(uuid)
      |> assign(status: "Put #{name(socket, uuid)} inside #{name(socket, box)}.")
    end)
  end

  defp pick(socket, %{kind: side, uuid: uuid}, other) do
    temporary? = not socket.assigns.permanent

    edit(socket, &Edits.add_link(&1, uuid, side, other, temporary?), fn socket ->
      socket
      |> select(uuid)
      |> assign(status: "Linked #{name(socket, uuid)} and #{name(socket, other)}.")
    end)
  end

  defp new_task(socket, name) do
    %Task{uuid: Edits.new_uuid(), description: name, temporary: not socket.assigns.permanent}
  end

  defp name(socket, uuid), do: Edits.name(socket.assigns.board.document, uuid)

  defp link_ends(%{"tag" => tag}, to) when tag != "", do: {nil, tag, to}
  defp link_ends(%{"from" => from}, to), do: {from, nil, to}

  defp show_bid(socket) do
    %{board: %{document: document}, hide_done: hide_done, hide_snoozed: hide_snoozed} =
      socket.assigns

    view = View.new(document, hide_done: hide_done, hide_snoozed: hide_snoozed)
    sections = TaskList.sections(document)
    {done, total} = TaskList.progress(sections)
    layout = if socket.assigns.live_action == :board, do: Layout.new(view)

    # It closes once its box holds no task.
    group = socket.assigns.group_tunnel_vision
    group = if group && TunnelVision.group?(document, group), do: group

    layout =
      if group && layout,
        do: TunnelVision.group_layout(view, layout, group) || %Layout{},
        else: layout

    socket
    |> drop_what_is_gone(document)
    |> assign(group_tunnel_vision: group)
    |> assign(
      sections: sections,
      done: done,
      total: total,
      finished_count: view.finished_count,
      snoozed_count: view.snoozed_count,
      standings: view.standings,
      drawn: MapSet.new(view.nodes, & &1.id),
      board_layout: layout
    )
    |> assign_problems()
    |> assign_search_hits()
  end

  # An undo, or another page, may have taken away what was selected.
  defp drop_what_is_gone(socket, document) do
    %{selected: selected, selected_link: ends, selected_group: group, picking: picking} =
      socket.assigns

    gone? = fn uuid -> uuid != nil and Edits.task(document, uuid) == nil end

    if gone?.(selected) or gone?.(picking && picking.uuid) or
         (ends != nil and Edits.link(document, ends) == nil) or
         (group != nil and Edits.parked(document, group) == []),
       do: select_nothing(socket),
       else: socket
  end

  # Why each task can't be picked, while picking.
  defp assign_problems(%{assigns: %{picking: nil}} = socket), do: assign(socket, problems: %{})

  defp assign_problems(%{assigns: %{picking: %{kind: kind, uuid: uuid}}} = socket) do
    document = socket.assigns.board.document

    problems =
      if kind == :box do
        for task <- document.tasks,
            problem = Edits.group_problem(document, uuid, task.uuid),
            into: %{},
            do: {task.uuid, problem}
      else
        Edits.link_problems(document, uuid, kind)
      end

    assign(socket, problems: problems)
  end

  # The tasks and tags the link bar offers for what is typed.
  defp hits(%{board: %{document: document}, picking: picking, query: query} = assigns) do
    wanted = query |> String.trim() |> String.downcase()
    matches? = &String.contains?(String.downcase(&1), wanted)

    {tasks, more} =
      document.tasks
      |> Enum.filter(&(matches?.(&1.description) and not is_map_key(assigns.problems, &1.uuid)))
      |> Enum.split(@hits)

    tags =
      for tag <- Edits.tags(document),
          picking.kind == :before,
          matches?.(tag),
          not Edits.tag_linked?(document, picking.uuid, tag),
          do: tag

    %{
      tasks:
        for task <- tasks do
          %{uuid: task.uuid, description: task.description, remark: remark(task, assigns)}
        end,
      more: length(more),
      tags: Enum.take(tags, @hits)
    }
  end

  defp remark(task, assigns) do
    box = if task.group, do: Edits.task(assigns.board.document, task.group).description

    [
      box && "in #{box}",
      task.gate && "gate",
      assigns.standings[task.uuid].done && "done",
      task.uuid not in assigns.drawn && "hidden"
    ]
    |> Enum.filter(& &1)
    |> Enum.join(" · ")
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        task: assigns.selected && Edits.task(assigns.board.document, assigns.selected),
        link: assigns.selected_link && Edits.link(assigns.board.document, assigns.selected_link)
      )

    ~H"""
    <Layouts.app flash={@flash} full_window={@live_action == :board}>
      <:bar>
        <form
          :if={@renaming}
          id="rename-bid"
          phx-submit="rename"
          phx-click-away="cancel_rename"
          class="min-w-0"
        >
          <input
            id="bid-name-input"
            name="name"
            value={@board.bid_name}
            aria-label="Bid name"
            autocomplete="off"
            phx-mounted={JS.focus() |> JS.dispatch("tapir:select")}
            class="input input-sm w-[min(28rem,70vw)] font-semibold text-base-content"
          />
        </form>
        <h1 :if={!@renaming} class="min-w-0 font-semibold">
          <button
            id="bid-name"
            type="button"
            phx-click="start_rename"
            title="Rename this bid"
            class="max-w-full cursor-pointer truncate rounded-field px-1 hover:bg-white/20"
          >
            {@board.bid_name}
          </button>
        </h1>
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
          <.bar_button
            id="undo"
            phx-click="undo"
            disabled={@board.history == []}
            title="Undo the last change (Ctrl+Z)"
          >
            Undo
          </.bar_button>
          <%= if @live_action == :board do %>
            <.bar_button
              id="tunnel-vision-button"
              phx-click="tunnel_vision_button"
              aria-pressed={to_string(@tunnel_vision_picking != nil or @group_tunnel_vision != nil)}
              disabled={@picking != nil}
              title={
                cond do
                  @group_tunnel_vision -> "Show the whole board again"
                  @tunnel_vision_picking -> "Stop picking (Esc)"
                  true -> "Pick up to three tasks to work on alone"
                end
              }
              class="gap-1.5 aria-pressed:bg-error"
            >
              <.tunnel_vision_icon />
              {if @group_tunnel_vision,
                do: "Tunnel Vision: #{Edits.task(@board.document, @group_tunnel_vision).description}",
                else: "Tunnel Vision"}
            </.bar_button>
            <.bar_button
              :if={@tunnel_vision_picking}
              id="tunnel-vision-start"
              phx-click="tunnel_vision_start"
              disabled={@tunnel_vision_picking == []}
              title="Open Tunnel Vision on the tasks picked"
              class="bg-white/15"
            >
              Start!
            </.bar_button>
            <.bar_button
              id="open-search"
              phx-click={JS.push("open_search") |> JS.focus(to: "#search-query")}
              aria-pressed={to_string(@search != nil)}
              disabled={@picking != nil or @tunnel_vision_picking != nil}
              title="Search names and notes (/)"
            >
              Search
            </.bar_button>
            <.bar_button
              id="permanent-mode"
              phx-click="toggle_permanent"
              aria-pressed={to_string(@permanent)}
              disabled={@board.from_scratch}
              title={
                if @permanent,
                  do: "New tasks and links join the checklist for every bid. Click to stop",
                  else: "Make new tasks and links join the checklist for every bid"
              }
              class="aria-pressed:bg-error"
            >
              Permanent mode
            </.bar_button>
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

      <div
        id="bid-keys"
        phx-hook="BidKeys"
        data-bid={@board.bid_name}
        role="status"
        class="sr-only"
      >
        {@status}
      </div>

      <p
        :if={@total == 0}
        id="no-tasks"
        class={["opacity-70", @live_action == :board && "p-8 text-center"]}
      >
        This bid has no tasks yet.
      </p>

      <%= if @live_action == :board do %>
        <.board
          :if={@board_layout.nodes != []}
          layout={@board_layout}
          selected={
            @selected || (@picking && @picking.uuid) ||
              (@selected_group && View.temporary_box_id(@selected_group))
          }
          selected_link={@selected_link}
          problems={@problems}
          search={@search}
          hits={@search_hits}
          picks={tunnel_vision_numbers(@tunnel_vision_picking)}
          darkened={@group_tunnel_vision != nil}
          draggable={@picking == nil and @tunnel_vision_picking == nil}
        />
        <p
          :if={@group_tunnel_vision && @board_layout.nodes == []}
          id="group-tunnel-vision-empty"
          class="absolute inset-0 grid place-items-center bg-[color-mix(in_oklch,var(--color-base-300),black_80%)] p-8 text-center text-white/70"
        >
          Everything in {Edits.task(@board.document, @group_tunnel_vision).description} is finished.
        </p>
        <button
          :if={@group_tunnel_vision}
          id="group-tunnel-vision-close"
          type="button"
          phx-click="close_group_tunnel_vision"
          aria-label="Show the whole board again"
          title="Show the whole board again (Esc)"
          class={[
            "btn absolute top-4 z-20 btn-circle btn-lg",
            if(@task, do: "right-[calc(min(400px,100%)+1rem)]", else: "right-5")
          ]}
        >
          <.icon name="hero-x-mark" class="size-6" />
        </button>
        <.search_card
          :if={@search}
          search={@search}
          hits={@search_hits}
          at={@search_at}
          hidden={@picking != nil}
        />
        <button
          :if={!@task and !@picking}
          id="add-task"
          type="button"
          phx-click="add_task"
          title="Add a task (N)"
          aria-label="Add a task"
          disabled={@group_tunnel_vision != nil}
          phx-mounted={pop_up()}
          phx-remove={drop_down("translate-y-[calc(100%+1rem)]", "scale-50")}
          class="btn absolute bottom-4 left-1/2 z-10 btn-circle -translate-x-1/2 border-0 bg-info text-white shadow-xl btn-xl hover:scale-105 hover:brightness-110 disabled:bg-info disabled:text-white disabled:opacity-25"
        >
          <.icon name="hero-plus" class="size-8" />
        </button>
        <%= if @task do %>
          <.details_panel
            document={@board.document}
            task={@task}
            standing={@standings[@task.uuid]}
            drawn={@drawn}
            fresh={@fresh == @task.uuid}
            show_details={@show_details}
            width_resets={@width_resets}
          />
          <.task_card
            document={@board.document}
            task={@task}
            here={@task.uuid in @drawn}
            armed={@armed}
            snoozing={@snoozing}
            parking={@parking}
          />
          <.tag_picker :if={@tags} task={@task} tags={@tags} />
        <% end %>
        <.group_panel :if={@selected_group} document={@board.document} name={@selected_group} />
        <.link_card :if={@link} document={@board.document} link={@link} />
        <.link_bar
          :if={@picking}
          document={@board.document}
          picking={@picking}
          query={@query}
          hits={hits(assigns)}
        />
        <.permanent_frame :if={@permanent} />
      <% end %>

      <.tunnel_vision_screen
        :if={@tunnel_vision_open}
        document={@board.document}
        pick={@tunnel_vision_pick}
      />

      <.shortcuts :if={@live_action == :board} id="shortcuts" />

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

  defp tunnel_vision_numbers(nil), do: %{}
  defp tunnel_vision_numbers(pick), do: pick |> Enum.with_index(1) |> Map.new()

  attr :class, :string, default: nil
  attr :rest, :global, include: ~w(disabled)
  slot :inner_block, required: true

  defp bar_button(assigns) do
    ~H"""
    <button type="button" class={[bar_button_class(), @class || "aria-pressed:bg-primary"]} {@rest}>
      {render_slot(@inner_block)}
    </button>
    """
  end

  defp bar_button_class do
    "btn btn-sm btn-ghost border-0 font-normal text-white shadow-none hover:bg-white/15 " <>
      "disabled:text-white/40"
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

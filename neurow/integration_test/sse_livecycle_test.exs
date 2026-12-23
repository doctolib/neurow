defmodule Neurow.IntegrationTest.SseLifecycleTest do
  use ExUnit.Case

  import SseHelper
  import SseHelper.HttpSse
  import JwtHelper

  alias Neurow.IntegrationTest.TestCluster

  setup do
    TestCluster.ensure_nodes_started()
    TestCluster.flush_history()
    SseHelper.HttpSse.ensure_started()
    {:ok, cluster_state: TestCluster.cluster_state()}
  end

  describe "timeout" do
    test "the SSE connection is timed-out by the server according to the server configuration", %{
      cluster_state: %{
        public_api_ports: [first_public_port | _other_ports]
      }
    } do
      subscribe(first_public_port, "test_topic", fn response ->
        assert response.status == 200

        assert_headers(response.headers, [
          {"access-control-allow-origin", "*"},
          {"cache-control", "no-cache, no-store, max-age=0, must-revalidate"},
          {"connection", "close"},
          {"content-type", "text/event-stream"},
          {"transfer-encoding", "chunked"}
        ])

        assert_initial_ping(response, 1_000)

        timeout_sse_event = assert_sse_chunk(response, 4_200)

        assert "timeout" == parse_sse_event(timeout_sse_event).event

        assert_sse_end(response)
      end)
    end
  end

  describe "keepalive" do
    test "the server periodically sends a ping event to keep the connection open", %{
      cluster_state: %{
        public_api_ports: [first_public_port | _other_ports]
      }
    } do
      override_keepalive(100)

      subscribe(
        first_public_port,
        "test_topic",
        fn response ->
          assert response.status == 200

          assert_headers(
            response.headers,
            [
              {"access-control-allow-origin", "*"},
              {"cache-control", "no-cache, no-store, max-age=0, must-revalidate"},
              {"connection", "close"},
              {"content-type", "text/event-stream"},
              {"transfer-encoding", "chunked"},
              {"x-sse-keepalive", "100"}
            ]
          )

          assert_initial_ping(response, 1_500)

          ping_sse_event = assert_sse_chunk(response, 1_500)
          assert "ping" == parse_sse_event(ping_sse_event).event
        end
      )
    end
  end

  describe "node shutdown" do
    setup do
      {node_name, public_api_port, _internal_api_port} = TestCluster.start_new_node()

      on_exit(fn ->
        TestCluster.shutdown_node(node_name)
      end)

      {:ok, node_name: node_name, public_api_port: public_api_port}
    end

    test "the client receives a 'reconnect' event when the node it is connected to is shutdowned",
         %{
           node_name: node_name,
           public_api_port: public_api_port
         } do
      Task.async(fn ->
        subscribe(public_api_port, "test_topic", fn response ->
          assert response.status == 200

          assert_initial_ping(response, 1_000)

          shutdown_sse_event = assert_sse_chunk(response, 5_000)

          assert "reconnect" == parse_sse_event(shutdown_sse_event).event

          assert_sse_end(response)
        end)
      end)

      TestCluster.shutdown_node(node_name)
    end
  end

  describe "header HTTP size" do
    test "supports HTTP headers up to 8k with the default configuration", %{
      cluster_state: %{
        public_api_ports: [first_public_port | _other_ports]
      }
    } do
      fake_cookie = String.duplicate("a", 8_000)

      subscribe(
        first_public_port,
        "test_topic",
        fn response ->
          assert response.status == 200
        end,
        cookie: fake_cookie
      )
    end
  end

  test "also supports GET HTTP requests for SSE subscription", %{
    cluster_state: %{
      public_api_ports: [first_public_port | _other_ports]
    }
  } do
    headers =
      [Authorization: "Bearer #{compute_jwt_token_in_req_header_public_api("test_topic")}"]

    response = Req.get!(subscribe_url(first_public_port), headers: headers, into: :self)

    assert response.status == 200

    assert_headers(response.headers, [
      {"access-control-allow-origin", "*"},
      {"cache-control", "no-cache, no-store, max-age=0, must-revalidate"},
      {"connection", "close"},
      {"content-type", "text/event-stream"},
      {"transfer-encoding", "chunked"}
    ])

    Req.cancel_async_response(response)
  end

  def override_timeout(timeout) do
    {:ok, default_timeout} = Application.fetch_env(:neurow, :sse_timeout)
    TestCluster.update_sse_timeout(timeout)

    on_exit(fn ->
      TestCluster.update_sse_timeout(default_timeout)
    end)
  end

  def override_keepalive(keepalive) do
    {:ok, default_keepalive} = Application.fetch_env(:neurow, :sse_keepalive)
    TestCluster.update_sse_keepalive(keepalive)

    on_exit(fn ->
      TestCluster.update_sse_keepalive(default_keepalive)
    end)
  end
end

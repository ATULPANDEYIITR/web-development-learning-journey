/*
 * Real-Time WebSocket Event Server
 * C++17
 *
 * Dependencies:
 *   Boost.Asio
 *   Boost.Beast
 *   nlohmann/json
 *
 * Compile:
 * g++ -std=c++17 -O2 realtime_server.cpp -o realtime_server \
 *     -lboost_system -lpthread
 *
 * Run:
 * ./realtime_server
 */

#include <boost/asio.hpp>
#include <boost/beast.hpp>
#include <boost/beast/websocket.hpp>
#include <nlohmann/json.hpp>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdlib>
#include <iostream>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

namespace asio = boost::asio;
namespace beast = boost::beast;
namespace websocket = beast::websocket;
using tcp = asio::ip::tcp;
using json = nlohmann::json;

constexpr std::size_t MAX_MESSAGE_SIZE = 16384;
constexpr std::size_t MAX_CLIENTS = 500;
constexpr std::size_t RATE_LIMIT = 20;
constexpr int RATE_WINDOW_SECONDS = 10;

std::atomic<bool> running{true};

class Session;
std::mutex clients_mutex;
std::unordered_map<std::string, std::shared_ptr<Session>> clients;

class Session : public std::enable_shared_from_this<Session> {
private:
    websocket::stream<tcp::socket> ws_;
    beast::flat_buffer buffer_;
    asio::steady_timer heartbeat_;
    std::string id_;
    std::mutex write_mutex_;

    std::vector<std::chrono::steady_clock::time_point> message_times_;

    bool rate_valid() {
        auto now = std::chrono::steady_clock::now();

        message_times_.erase(
            std::remove_if(
                message_times_.begin(),
                message_times_.end(),
                [now](const auto& timestamp) {
                    return std::chrono::duration_cast<
                        std::chrono::seconds
                    >(now - timestamp).count() >= RATE_WINDOW_SECONDS;
                }
            ),
            message_times_.end()
        );

        if (message_times_.size() >= RATE_LIMIT) return false;

        message_times_.push_back(now);
        return true;
    }

    void send_json(const json& payload) {
        auto self = shared_from_this();
        auto serialized = payload.dump();

        asio::post(ws_.get_executor(),
            [self, serialized]() {
                if (!self->ws_.is_open()) return;

                self->ws_.text(true);

                self->ws_.async_write(
                    asio::buffer(serialized),
                    [self](beast::error_code ec, std::size_t) {
                        if (ec) self->stop();
                    }
                );
            }
        );
    }

    void broadcast(const json& payload, const std::string& exclude = "") {
        std::vector<std::shared_ptr<Session>> recipients;

        {
            std::lock_guard<std::mutex> lock(clients_mutex);

            for (const auto& [id, session] : clients) {
                if (id != exclude) recipients.push_back(session);
            }
        }

        for (const auto& recipient : recipients) {
            recipient->send_json(payload);
        }
    }

    void process_message(const std::string& raw) {
        if (!rate_valid()) {
            send_json({
                {"event", "error"},
                {"message", "Rate limit exceeded"}
            });
            return;
        }

        json message;

        try {
            message = json::parse(raw);
        } catch (...) {
            send_json({
                {"event", "error"},
                {"message", "Invalid JSON"}
            });
            return;
        }

        if (!message.is_object() || !message.contains("event") ||
            !message["event"].is_string()) {
            send_json({
                {"event", "error"},
                {"message", "Invalid event"}
            });
            return;
        }

        std::string event = message["event"];

        if (event == "ping") {
            send_json({
                {"event", "pong"},
                {"timestamp", std::time(nullptr)}
            });
        }
        else if (event == "publish") {
            if (!message.contains("channel") ||
                !message["channel"].is_string()) {
                send_json({
                    {"event", "error"},
                    {"message", "Invalid channel"}
                });
                return;
            }

            std::string channel = message["channel"];

            if (channel.empty() || channel.size() > 100) {
                send_json({
                    {"event", "error"},
                    {"message", "Invalid channel length"}
                });
                return;
            }

            json data = message.value("data", json(nullptr));

            broadcast({
                {"event", "message"},
                {"channel", channel},
                {"data", data},
                {"sender", id_},
                {"timestamp", std::time(nullptr)}
            });
        }
        else if (event == "subscribe") {
            if (!message.contains("channel") ||
                !message["channel"].is_string()) {
                send_json({
                    {"event", "error"},
                    {"message", "Invalid channel"}
                });
                return;
            }

            std::string channel = message["channel"];

            if (channel.empty() || channel.size() > 100) {
                send_json({
                    {"event", "error"},
                    {"message", "Invalid channel"}
                });
                return;
            }

            send_json({
                {"event", "subscribed"},
                {"channel", channel}
            });
        }
        else {
            send_json({
                {"event", "error"},
                {"message", "Unsupported event"}
            });
        }
    }

    void read() {
        auto self = shared_from_this();

        ws_.async_read(buffer_,
            [self](beast::error_code ec, std::size_t) {
                if (ec) {
                    self->stop();
                    return;
                }

                if (!self->ws_.got_text()) {
                    self->send_json({
                        {"event", "error"},
                        {"message", "Binary messages unsupported"}
                    });
                } else {
                    std::string message = beast::buffers_to_string(
                        self->buffer_.data()
                    );

                    self->process_message(message);
                }

                self->buffer_.consume(self->buffer_.size());

                if (self->ws_.is_open()) self->read();
            }
        );
    }

    void stop() {
        if (!ws_.is_open()) return;

        beast::error_code ec;
        ws_.next_layer().shutdown(tcp::socket::shutdown_both, ec);
        ws_.next_layer().close(ec);

        {
            std::lock_guard<std::mutex> lock(clients_mutex);
            clients.erase(id_);
        }

        std::cout << "Disconnected: " << id_ << '\n';
    }

public:
    explicit Session(tcp::socket socket)
        : ws_(std::move(socket)),
          heartbeat_(ws_.get_executor()),
          id_(std::to_string(
              std::chrono::steady_clock::now().time_since_epoch().count()
          )) {}

    void run() {
        ws_.read_message_max(MAX_MESSAGE_SIZE);

        auto self = shared_from_this();

        ws_.async_accept([self](beast::error_code ec) {
            if (ec) return;

            {
                std::lock_guard<std::mutex> lock(clients_mutex);

                if (clients.size() >= MAX_CLIENTS) {
                    self->ws_.async_close(
                        websocket::close_code::try_again_later,
                        [](beast::error_code) {}
                    );
                    return;
                }

                clients[self->id_] = self;
            }

            self->send_json({
                {"event", "connected"},
                {"client_id", self->id_}
            });

            self->read();
        });
    }
};

class Listener : public std::enable_shared_from_this<Listener> {
private:
    asio::io_context& context_;
    tcp::acceptor acceptor_;

public:
    Listener(asio::io_context& context, unsigned short port)
        : context_(context), acceptor_(context) {

        tcp::endpoint endpoint(
            asio::ip::make_address("127.0.0.1"),
            port
        );

        beast::error_code ec;

        acceptor_.open(endpoint.protocol(), ec);
        if (ec) throw beast::system_error(ec);

        acceptor_.set_option(
            asio::socket_base::reuse_address(true), ec
        );

        acceptor_.bind(endpoint, ec);
        if (ec) throw beast::system_error(ec);

        acceptor_.listen(asio::socket_base::max_listen_connections, ec);
        if (ec) throw beast::system_error(ec);
    }

    void run() {
        accept();
    }

private:
    void accept() {
        acceptor_.async_accept(
            asio::make_strand(context_),
            [self = shared_from_this()](
                beast::error_code ec,
                tcp::socket socket
            ) {
                if (!ec) {
                    std::make_shared<Session>(
                        std::move(socket)
                    )->run();
                }

                if (self->acceptor_.is_open()) self->accept();
            }
        );
    }
};

int main() {
    try {
        asio::io_context context;

        auto listener = std::make_shared<Listener>(context, 8767);
        listener->run();

        std::cout << "WebSocket server: ws://127.0.0.1:8767\n";

        context.run();
    }
    catch (const std::exception& ex) {
        std::cerr << "Server error: " << ex.what() << '\n';
        return EXIT_FAILURE;
    }

    return EXIT_SUCCESS;
}

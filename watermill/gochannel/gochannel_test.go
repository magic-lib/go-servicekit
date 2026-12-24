package gochannel_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/ThreeDotsLabs/watermill/message"
	"github.com/magic-lib/go-servicekit/watermill/gochannel"
)

func waitFor(t *testing.T, ch <-chan string, want string) {
	t.Helper()
	select {
	case got := <-ch:
		if got != want {
			t.Fatalf("收到 %q，期望 %q", got, want)
		}
	case <-time.After(3 * time.Second):
		t.Fatalf("超时未收到 %q", want)
	}
}

func TestPubSub(t *testing.T) {
	ps := gochannel.New() // 不设命名空间，第一个订阅也要能收到消息
	defer ps.Close()

	first, failed, second := make(chan string, 10), make(chan string, 10), make(chan string, 10)
	subscribe := func(topic string, ch chan string, ret error) {
		if err := ps.Subscribe(topic, func(_, data string) error {
			ch <- data
			return ret
		}); err != nil {
			t.Fatal(err)
		}
	}
	subscribe("aaaa", first, nil)
	subscribe("aaaa", failed, errors.New("aaa error"))
	subscribe("bbbb", second, nil)

	for topic, data := range map[string]string{"aaaa": "hello aaaa", "bbbb": "hello bbbb"} {
		id, err := ps.Publish(context.Background(), topic, &message.Message{UUID: topic, Payload: []byte(data)})
		if err != nil || id != topic {
			t.Fatalf("发布 %s 失败: id=%s err=%v", topic, id, err)
		}
	}

	waitFor(t, first, "hello aaaa")
	waitFor(t, second, "hello bbbb")
	for i := 0; i < 4; i++ { // 首次处理 + 默认重试 3 次
		waitFor(t, failed, "hello aaaa")
	}
}

# python连接kafka

## 安装依赖
```bash
pip install aiokafka
```

生产者的代码
```python
import asyncio
import ssl
from pathlib import Path
from aiokafka import AIOKafkaProducer


async def producer_test():
    ca_file = Path(__file__).resolve().parent / "ca.crt"

    ssl_context = ssl.create_default_context(
        cafile=str(ca_file)
    )

    producer = AIOKafkaProducer(
        bootstrap_servers="192.168.2.130:9092",
        security_protocol="SASL_SSL",
        sasl_mechanism="PLAIN",
        sasl_plain_username="admin",
        sasl_plain_password="12345678",
        ssl_context=ssl_context,
        key_serializer=lambda key: key.encode("utf-8"),
        value_serializer=lambda value: value.encode("utf-8"),
    )

    try:
        await producer.start()
        for i in range(100):
            result = await producer.send_and_wait(
                topic="agent-task",
                key="user_001",
                value=f"{i}",
            )



    finally:
        await producer.stop()


asyncio.run(producer_test())
```

消费者的代码
```python
import asyncio
import ssl
from pathlib import Path
from aiokafka import AIOKafkaConsumer

async def consumer_test():
    ca_file = Path(__file__).resolve().parent / "ca.crt"

    ssl_context = ssl.create_default_context(
        cafile=str(ca_file)
    )

    consumer = AIOKafkaConsumer(
        "agent-task",
        bootstrap_servers="192.168.2.130:9092",
        security_protocol="SASL_SSL",
        sasl_mechanism="PLAIN",
        sasl_plain_username="admin",
        sasl_plain_password="12345678",
        ssl_context=ssl_context,
        group_id="agent-worker",
        key_deserializer=lambda k: k.decode("utf-8"),
        value_deserializer=lambda v: v.decode("utf-8"),
        enable_auto_commit=False,
    )
    try:
        await consumer.start()
        print("Kafka 消费者启动成功")
        async for message in consumer:
            print("=" * 40)
            print("Topic:", message.topic)
            print("Partition:", message.partition)
            print("Offset:", message.offset)
            print("Key:", message.key)
            print("Value:", message.value)

            # 处理成功后提交
            await consumer.commit()

    except Exception as e:
        print("消费异常:", repr(e))
        raise

    finally:
        await consumer.stop()

asyncio.run(consumer_test())
```
import json
import os
import resource
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), 'lib'))
import quickjs


def transform(source, config):
    context = quickjs.Context()
    context.set_memory_limit(64 * 1024 * 1024)
    context.set_max_stack_size(512 * 1024)
    context.set_time_limit(1)
    context.eval('const console = {log(){}, warn(){}, error(){}};')
    context.eval(source)
    context.set('__profile', context.parse_json(json.dumps(config, allow_nan=False)))
    result = context.eval('JSON.stringify(main(__profile))')
    if not isinstance(result, str) or len(result) > 8 * 1024 * 1024:
        raise ValueError('main 必须返回配置对象，输出最多 8 MiB')
    return json.loads(result)


if __name__ == '__main__':
    resource.setrlimit(resource.RLIMIT_AS, (256 * 1024 ** 2,) * 2)
    try:
        json.dump({'config': transform(**json.load(sys.stdin))}, sys.stdout)
    except (ValueError, TypeError, quickjs.JSException, RecursionError) as error:
        json.dump({'error': str(error)[:500]}, sys.stdout)

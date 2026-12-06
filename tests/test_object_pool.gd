extends GdUnitTestSuite


class Item extends RefCounted:
	var value := -1
	var enabled := false


func _reset(item: Item) -> void:
	item.value = 0
	item.enabled = true


func _disable(item: Item) -> void:
	item.enabled = false


func _item() -> Item:
	return Item.new()


func test_reuse_resets_values_and_duplicate_returns_do_not_duplicate_capacity() -> void:
	var pool := ObjectPool.new(_item, _reset, _disable, 1, 1, ObjectPool.Overflow.REJECT)
	pool.prewarm()
	var first := pool.acquire() as Item
	first.value = 34
	pool.release(first)
	pool.release(first)
	assert_bool(first.enabled).is_false()
	var next := pool.acquire() as Item
	assert_that(next).is_same(first)
	assert_bool(next.enabled).is_true()
	assert_int(next.value).is_zero()
	assert_that(pool.acquire()).is_null()
	assert_int(pool.stats().rejected).is_equal(1)


func test_enemy_capacity_doubles_once_then_rejects_until_return() -> void:
	var pool := ObjectPool.new(_item, _reset, _disable, 8, 16, ObjectPool.Overflow.REJECT)
	pool.prewarm()
	var first := pool.acquire()
	for i in 7:
		pool.acquire()
	assert_int(pool.stats().capacity).is_equal(8)
	pool.acquire()
	assert_int(pool.stats().capacity).is_equal(16)
	for i in 7:
		pool.acquire()
	assert_that(pool.acquire()).is_null()
	pool.release(first)
	assert_that(pool.acquire()).is_same(first)
	pool.clear_active()
	pool.prewarm()
	assert_int(pool.stats().active).is_zero()
	assert_int(pool.stats().capacity).is_equal(16)
	assert_int(pool.stats().peak).is_equal(16)
	assert_int(pool.stats().rejected).is_equal(1)


func test_empty_pool_returns_null() -> void:
	var pool := ObjectPool.new(_item, _reset, _disable, 0, 0, ObjectPool.Overflow.RECYCLE_OLDEST)
	pool.prewarm()
	assert_that(pool.acquire()).is_null()


func test_disabling_growth_retires_excess_borrowers_as_they_return() -> void:
	var discarded: Array[Object] = []
	var pool := ObjectPool.new(_item, _reset, _disable, 1, 4, ObjectPool.Overflow.REJECT,
			true, func(item: Item): discarded.append(item))
	pool.prewarm()
	var first := pool.acquire() as Item
	var second := pool.acquire() as Item
	first.value = 7
	pool.reconfigure(1, false)
	assert_int(pool.active_count()).is_equal(2)
	assert_int(first.value).is_equal(7)
	assert_bool(second.enabled).is_true()
	assert_that(pool.acquire()).is_null()
	pool.release(second)
	assert_that(discarded).is_equal([second])
	assert_bool(second.enabled).is_false()
	assert_int(pool.stats().capacity).is_equal(1)
	assert_that(pool.acquire()).is_null()
	pool.release(first)
	assert_that(pool.acquire()).is_same(first)
	assert_int(first.value).is_zero()

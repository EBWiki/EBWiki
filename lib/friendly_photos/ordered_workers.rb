# frozen_string_literal: true

module FriendlyPhotos
  # Runs a block over a list on a few threads and returns the results in the
  # list's order. on_result is called once per result, one call at a time.
  class OrderedWorkers
    def initialize(count:, on_result: nil)
      @count = [count.to_i, 1].max
      @on_result = on_result
    end

    def map(items, &work)
      queue = Queue.new
      items.each_with_index { |item, index| queue << [item, index] }
      results = Array.new(queue.size)
      lock = Mutex.new
      Array.new(@count) { Thread.new { drain(queue, results, lock, work) } }.each(&:join)
      results
    end

    private

    def drain(queue, results, lock, work)
      loop do
        item, index = queue.pop(true)
        result = work.call(item)
        lock.synchronize do
          results[index] = result
          @on_result&.call(result)
        end
      end
    rescue ThreadError
      nil
    end
  end
end

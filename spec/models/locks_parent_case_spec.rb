# frozen_string_literal: true

require 'rails_helper'

RSpec.describe LocksParentCase do
  let(:user) { create(:user) }
  let!(:kase) { create(:case) }

  it 'rejects a comment on a case that was deleted after it was loaded' do
    stale = Case.find(kase.id)
    Case.find(kase.id).destroy!

    comment = Comment.new(commentable: stale, user: user, content: 'Late comment')
    expect(comment.save).to be(false)
    expect(comment.errors[:base]).to include('The case no longer exists.')
  end

  it 'saves a comment on a case that exists' do
    expect { create(:comment, commentable: kase, user: user) }.to change(Comment, :count).by(1)
  end

  # Two real database connections: one holds the case row the way
  # shooting_records:delete_untouched does, then deletes it; the other tries to
  # comment on the case it loaded before the delete.
  it 'waits for a delete that holds the case row, then refuses the comment', :aggregate_failures do
    loaded = Case.find(kase.id)
    locked = Queue.new
    go = Queue.new
    deleter = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        ActiveRecord::Base.transaction do
          Case.where(id: kase.id).lock.pluck(:id)
          locked << true
          go.pop
          Case.find(kase.id).destroy!
        end
      end
    end
    locked.pop

    result = nil
    commenter = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        result = Comment.new(commentable: loaded, user: user, content: 'Racing comment').save
      end
    end
    sleep 0.5
    expect(commenter).to be_alive # blocked on the case row lock

    go << true
    deleter.join
    commenter.join(5)
    expect(result).to be(false)
    expect(Comment.where(commentable_type: 'Case', commentable_id: kase.id)).to be_empty
  end
end

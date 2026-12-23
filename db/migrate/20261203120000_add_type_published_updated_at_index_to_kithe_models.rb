class AddTypePublishedUpdatedAtIndexToKitheModels < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :kithe_models, [:type, :published, :updated_at], algorithm: :concurrently
  end
end

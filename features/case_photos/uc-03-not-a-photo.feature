@UC-03
Feature: UC-03 An editor tries a file that is not a photo
  Only JPG, PNG and GIF photos are accepted. Anything else is refused with a
  message, and so is a file named like a photo that isn't one.

  Background:
    Given I am signed in as an editor
    And a case exists

  Scenario: A text file is refused, naming the allowed types
    When I upload "notes.txt" on the case's edit page
    Then the case is not saved
    And I see "allowed types: jpg, jpeg, gif, png"
    And the case has no photo

  Scenario: A text file renamed to .png is refused as unreadable
    When I upload "renamed_text.png" on the case's edit page
    Then the case is not saved
    And I see "could not be read as a JPG, PNG or GIF photo"
    And the case has no photo
